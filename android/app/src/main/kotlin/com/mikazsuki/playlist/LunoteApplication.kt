package com.mikazsuki.playlist

import android.app.Application

/**
 * Installs NetEase direct-routing / VPN-bypass hooks at earliest process launch
 * so background AudioService playback is protected even before MainActivity runs.
 */
class LunoteApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        DirectNetworkController.init(this)
    }
}
