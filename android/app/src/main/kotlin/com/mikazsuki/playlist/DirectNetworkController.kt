package com.mikazsuki.playlist

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.util.Log
import java.io.IOException
import java.net.Proxy
import java.net.ProxySelector
import java.net.SocketAddress
import java.net.URI

/**
 * Keeps NetEase Music requests, covers, and ExoPlayer audio streams on the
 * device's physical network (Wi-Fi / Ethernet / Cellular) even when a local
 * VPN proxy client such as FlClash / Clash / v2rayNG is active.
 *
 * Two complementary layers are coordinated here:
 * 1. A process-wide [ProxySelector] that bypasses any HTTP proxy configured via
 *    `VpnService.Builder.setHttpProxy` or Wi-Fi proxy settings for NetEase hosts,
 *    and automatically re-wraps itself if Android replaces the default selector.
 * 2. On Android 6.0+ (API 23+), [ConnectivityManager.bindProcessToNetwork] binds
 *    the process to the highest-priority non-VPN physical network whenever a
 *    [NetworkCapabilities.TRANSPORT_VPN] network is active. This uses Android's
 *    official `allowBypass()` contract (enabled by default in FlClash) so audio
 *    traffic never enters the TUN interface. When the VPN disallows bypass or
 *    Lockdown VPN is enabled, `bindProcessToNetwork` cleanly returns `false`
 *    without breaking connectivity.
 * 3. Temporary reference-counted [pushSystemRoutingHold] / [popSystemRoutingHold]
 *    releases the physical binding while explicitly querying GitHub Releases so
 *    in-app updates can still leverage the user's VPN when mirrors fail.
 */
object DirectNetworkController {
    private const val TAG = "LunoteDirectNet"

    private val directNeteaseSuffixes = arrayOf(
        "163.com",
        "126.net",
        "127.net",
        "netease.com",
        "163yun.com",
        "126.com",
        "163.cn",
        "163jiasu.com",
        "166cdn.com",
        "ydstatic.com"
    )

    private val lock = Any()
    private var initialized = false
    private var connectivityManager: ConnectivityManager? = null
    private val physicalNetworks = LinkedHashMap<Network, NetworkCapabilities>()
    private val vpnNetworks = LinkedHashSet<Network>()

    @Volatile
    private var directBypassEnabled = true
    @Volatile
    private var systemRoutingHoldCount = 0

    private var boundNetwork: Network? = null
    private var vpnBypassActive = false
    private var vpnBypassBlocked = false

    fun isDirectNeteaseHost(host: String?): Boolean {
        val h = host?.trim()?.lowercase() ?: return false
        if (h.isEmpty()) return false
        return directNeteaseSuffixes.any { s -> h == s || h.endsWith(".$s") }
    }

    private class DirectNeteaseProxySelector(
        private val delegate: ProxySelector?
    ) : ProxySelector() {
        override fun select(uri: URI?): List<Proxy> {
            if (directBypassEnabled &&
                systemRoutingHoldCount == 0 &&
                isDirectNeteaseHost(uri?.host)
            ) {
                return listOf(Proxy.NO_PROXY)
            }
            return delegate?.select(uri) ?: listOf(Proxy.NO_PROXY)
        }

        override fun connectFailed(uri: URI?, sa: SocketAddress?, ioe: IOException?) {
            delegate?.connectFailed(uri, sa, ioe)
        }
    }

    fun init(context: Context) {
        synchronized(lock) {
            ensureProxySelectorLocked()
            if (initialized) {
                reconcileBindingLocked()
                return
            }
            val appCtx = context.applicationContext
            val cm = appCtx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            connectivityManager = cm
            initialized = true
            if (cm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                seedExistingNetworksLocked(cm)
                registerCallbacksLocked(cm)
                reconcileBindingLocked()
            }
        }
    }

    fun onActivityResume() {
        synchronized(lock) {
            ensureProxySelectorLocked()
            connectivityManager?.let { cm ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    seedExistingNetworksLocked(cm)
                    reconcileBindingLocked()
                }
            }
        }
    }

    fun setDirectBypassEnabled(enabled: Boolean): Map<String, Any> {
        synchronized(lock) {
            directBypassEnabled = enabled
            ensureProxySelectorLocked()
            reconcileBindingLocked()
            return statusLocked()
        }
    }

    fun pushSystemRoutingHold() {
        synchronized(lock) {
            systemRoutingHoldCount += 1
            reconcileBindingLocked()
        }
    }

    fun popSystemRoutingHold() {
        synchronized(lock) {
            if (systemRoutingHoldCount > 0) {
                systemRoutingHoldCount -= 1
            }
            reconcileBindingLocked()
        }
    }

    fun status(): Map<String, Any> {
        synchronized(lock) {
            ensureProxySelectorLocked()
            reconcileBindingLocked()
            return statusLocked()
        }
    }

    private fun statusLocked(): Map<String, Any> {
        val best = pickBestPhysicalNetworkLocked()
        val caps = best?.let { physicalNetworks[it] }
        val transport = when {
            caps == null -> "none"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            else -> "other"
        }
        return mapOf(
            "enabled" to directBypassEnabled,
            "vpnActive" to vpnNetworks.isNotEmpty(),
            "vpnBypassed" to vpnBypassActive,
            "vpnBypassBlocked" to vpnBypassBlocked,
            "physicalTransport" to transport
        )
    }

    private fun ensureProxySelectorLocked() {
        val current = ProxySelector.getDefault()
        if (current !is DirectNeteaseProxySelector) {
            ProxySelector.setDefault(DirectNeteaseProxySelector(current))
        }
    }

    @Suppress("DEPRECATION")
    private fun seedExistingNetworksLocked(cm: ConnectivityManager) {
        try {
            val all = cm.allNetworks
            if (all.isEmpty()) return
            val seen = all.toSet()
            vpnNetworks.retainAll(seen)
            physicalNetworks.keys.retainAll(seen)
            for (network in all) {
                val caps = cm.getNetworkCapabilities(network) ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                    vpnNetworks.add(network)
                    physicalNetworks.remove(network)
                } else if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                    physicalNetworks[network] = caps
                    vpnNetworks.remove(network)
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "seedExistingNetworks failed", e)
        }
    }

    private fun registerCallbacksLocked(cm: ConnectivityManager) {
        val physicalRequest = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        val physicalCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                synchronized(lock) {
                    val caps = cm.getNetworkCapabilities(network)
                    if (caps != null && !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                        physicalNetworks[network] = caps
                    }
                    ensureProxySelectorLocked()
                    reconcileBindingLocked()
                }
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities
            ) {
                synchronized(lock) {
                    if (networkCapabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                        physicalNetworks.remove(network)
                        vpnNetworks.add(network)
                    } else if (networkCapabilities.hasCapability(
                            NetworkCapabilities.NET_CAPABILITY_INTERNET
                        )
                    ) {
                        physicalNetworks[network] = networkCapabilities
                    } else {
                        physicalNetworks.remove(network)
                    }
                    ensureProxySelectorLocked()
                    reconcileBindingLocked()
                }
            }

            override fun onLost(network: Network) {
                synchronized(lock) {
                    physicalNetworks.remove(network)
                    if (boundNetwork == network) {
                        boundNetwork = null
                    }
                    reconcileBindingLocked()
                }
            }
        }

        val vpnRequest = NetworkRequest.Builder()
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .addTransportType(NetworkCapabilities.TRANSPORT_VPN)
            .build()
        val vpnCallback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                synchronized(lock) {
                    vpnNetworks.add(network)
                    physicalNetworks.remove(network)
                    ensureProxySelectorLocked()
                    reconcileBindingLocked()
                }
            }

            override fun onLost(network: Network) {
                synchronized(lock) {
                    vpnNetworks.remove(network)
                    ensureProxySelectorLocked()
                    reconcileBindingLocked()
                }
            }
        }

        runCatching { cm.registerNetworkCallback(physicalRequest, physicalCallback) }
            .onFailure { Log.w(TAG, "registerNetworkCallback(physical) failed", it) }
        runCatching { cm.registerNetworkCallback(vpnRequest, vpnCallback) }
            .onFailure { Log.w(TAG, "registerNetworkCallback(vpn) failed", it) }
    }

    private fun pickBestPhysicalNetworkLocked(): Network? {
        var bestNetwork: Network? = null
        var bestScore = Int.MIN_VALUE
        for ((network, caps) in physicalNetworks) {
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            var score = 0
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                score += 100
            }
            score += when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> 40
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> 30
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> 10
                else -> 5
            }
            if (score > bestScore) {
                bestScore = score
                bestNetwork = network
            }
        }
        return bestNetwork
    }

    private fun reconcileBindingLocked() {
        val cm = connectivityManager ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val wantPhysical =
            directBypassEnabled && systemRoutingHoldCount == 0 && vpnNetworks.isNotEmpty()
        if (!wantPhysical) {
            if (boundNetwork != null || cm.boundNetworkForProcess != null) {
                runCatching { cm.bindProcessToNetwork(null) }
                boundNetwork = null
            }
            vpnBypassActive = false
            vpnBypassBlocked = false
            return
        }
        val target = pickBestPhysicalNetworkLocked()
        if (target == null) {
            if (boundNetwork != null || cm.boundNetworkForProcess != null) {
                runCatching { cm.bindProcessToNetwork(null) }
                boundNetwork = null
            }
            vpnBypassActive = false
            vpnBypassBlocked = false
            return
        }
        if (boundNetwork == target && cm.boundNetworkForProcess == target) {
            vpnBypassActive = true
            vpnBypassBlocked = false
            return
        }
        val ok = runCatching { cm.bindProcessToNetwork(target) }.getOrDefault(false)
        if (ok) {
            boundNetwork = target
            vpnBypassActive = true
            vpnBypassBlocked = false
        } else {
            boundNetwork = null
            vpnBypassActive = false
            vpnBypassBlocked = true
        }
    }
}
