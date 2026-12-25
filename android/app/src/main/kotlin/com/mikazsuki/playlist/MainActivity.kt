package com.mikazsuki.playlist

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.Proxy
import java.net.ProxySelector
import java.net.SocketAddress
import java.net.URI

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val UPDATER_CHANNEL = "com.mikazsuki.playlist/updater"
        @Volatile
        private var neteaseProxyBypassInstalled = false
        @Volatile
        private var activeChannelOwner = 0

        private val directNeteaseSuffixes = arrayOf(
            "163.com",
            "126.net",
            "127.net",
            "netease.com",
            "163yun.com"
        )

        private fun isDirectNeteaseHost(host: String?): Boolean {
            val h = host?.lowercase() ?: return false
            return directNeteaseSuffixes.any { s -> h == s || h.endsWith(".$s") }
        }

        private fun installDirectNeteaseProxyBypass() {
            if (neteaseProxyBypassInstalled) return
            neteaseProxyBypassInstalled = true
            val delegate = ProxySelector.getDefault()
            ProxySelector.setDefault(object : ProxySelector() {
                override fun select(uri: URI?): List<Proxy> {
                    if (isDirectNeteaseHost(uri?.host)) {
                        return listOf(Proxy.NO_PROXY)
                    }
                    return delegate?.select(uri) ?: listOf(Proxy.NO_PROXY)
                }

                override fun connectFailed(uri: URI?, sa: SocketAddress?, ioe: IOException?) {
                    delegate?.connectFailed(uri, sa, ioe)
                }
            })
        }
    }

    private val lyrics by lazy { FloatingLyrics(this) }
    private var folderRequest: MethodChannel.Result? = null
    private var storageChannel: MethodChannel? = null
    private var updaterChannel: MethodChannel? = null
    private val ownerId = System.identityHashCode(this)

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 5713) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val pending = folderRequest ?: return
        folderRequest = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return pending.success(null)
        try {
            contentResolver.takePersistableUriPermission(uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            pending.success(uri.toString())
        } catch (_: Exception) {
            pending.error("folder", null, null)
        }
    }

    private fun exportSong(tree: String, group: String, source: File) {
        val canonicalSource = source.canonicalFile
        val canonicalParent = canonicalSource.parentFile
        require(
            canonicalParent != null &&
                canonicalParent.parentFile == cacheDir.canonicalFile &&
                canonicalParent.name.startsWith("lunote-song-")
        )
        val root = requireNotNull(DocumentFile.fromTreeUri(this, Uri.parse(tree)))
        val dir = if (group.isBlank()) root else root.findFile(group) ?: root.createDirectory(group)
        val ext = canonicalSource.extension.lowercase()
        val mime = if (ext == "lrc") "application/octet-stream" else
            android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                ?: "audio/*"
        val out = requireNotNull(dir?.createFile(mime, canonicalSource.name))
        try {
            requireNotNull(contentResolver.openOutputStream(out.uri)).use { stream ->
                canonicalSource.inputStream().use { it.copyTo(stream) }
            }
        } catch (e: Exception) {
            out.delete()
            throw e
        }
    }

    override fun onDestroy() {
        val pendingFolder = folderRequest
        folderRequest = null
        pendingFolder?.success(null)
        val isOwner = activeChannelOwner == ownerId
        lyrics.dispose(clearChannel = isOwner)
        if (isOwner) {
            storageChannel?.setMethodCallHandler(null)
            updaterChannel?.setMethodCallHandler(null)
            activeChannelOwner = 0
        }
        storageChannel = null
        updaterChannel = null
        super.onDestroy()
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        lyrics.relayout()
    }

    override fun onResume() {
        super.onResume()
        lyrics.onResume()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        installDirectNeteaseProxyBypass()

        // Route hardware volume keys to Media volume and signal Android this is a music player
        volumeControlStream = AudioManager.STREAM_MUSIC

        // Request POST_NOTIFICATIONS at runtime on Android 13+ so system media controls & lock screen card appear
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001
                )
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeChannelOwner = ownerId
        storageChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lunote/storage").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> {
                        if (folderRequest != null) return@setMethodCallHandler result.error("busy", null, null)
                        folderRequest = result
                        try {
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), 5713)
                        } catch (_: Exception) {
                            folderRequest = null
                            result.error("folder", null, null)
                        }
                    }
                    "appSize" -> result.success((listOf(applicationInfo.sourceDir) +
                        applicationInfo.splitSourceDirs.orEmpty()).sumOf { File(it).length() })
                    "export" -> {
                        val tree = call.argument<String>("tree")
                        val group = call.argument<String>("group")
                        val path = call.argument<String>("path")
                        if (tree.isNullOrBlank() || group == null || path.isNullOrBlank()) {
                            result.error("export", "invalid arguments", null)
                            return@setMethodCallHandler
                        }
                        val source = File(path)
                        kotlin.concurrent.thread {
                            try {
                                exportSong(tree, group, source)
                                runOnUiThread { result.success(null) }
                            } catch (_: Exception) {
                                runOnUiThread { result.error("export", null, null) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        lyrics.connect(flutterEngine.dartExecutor.binaryMessenger)
        updaterChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success("invalid_path")
                            return@setMethodCallHandler
                        }
                        result.success(launchApkInstaller(path))
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun launchApkInstaller(filePath: String): String {
        val file = File(filePath)
        if (!file.exists()) return "missing_file"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            try {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                return "need_permission"
            } catch (_: Exception) {
                return "permission_error"
            }
        }

        return try {
            val uri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            } else {
                Uri.fromFile(file)
            }
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            "launched"
        } catch (_: Exception) {
            "launch_failed"
        }
    }
}
