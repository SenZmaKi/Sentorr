package com.sentorr.sentorr

import android.content.Context
import android.net.wifi.WifiManager
import android.os.PowerManager
import android.util.Log

/// Keeps the processor and Wi-Fi up while this phone controls another
/// device. Playing sound here does that by itself; a silent remote would
/// sleep, and its buttons with it.
class RemoteAwake(context: Context) {
    private val processor = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Sentorr:remote")
        .apply { setReferenceCounted(false) }

    @Suppress("DEPRECATION")
    private val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
        // The newer low latency mode only works with the screen on.
        .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "Sentorr:remote")
        .apply { setReferenceCounted(false) }

    fun hold(wanted: Boolean) {
        if (wanted == processor.isHeld) return
        if (wanted) {
            processor.acquire()
            wifi.acquire()
        } else {
            wifi.release()
            processor.release()
        }
        Log.i("SentorrMediaSession", if (wanted) "Staying awake as a remote" else "Free to sleep")
    }
}
