package com.sentorr.sentorr

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.ServiceCompat

/// Holds the process up while something plays here or on a device this
/// phone controls. MediaSessionHost owns the session; this only keeps it
/// reachable with the app in the background.
class MediaPlaybackService : Service() {
    private var foreground = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // A button on the notification, before Android 13.
        intent?.action?.let(MediaSessionHost::act)
        if (!MediaSessionHost.serve(this)) stopSelf()
        // A restarted process has no player to control.
        return START_NOT_STICKY
    }

    /// [promote] asks for the foreground again: Android may have taken it
    /// away during a long pause.
    fun show(notification: Notification, promote: Boolean) {
        if (foreground && !promote) {
            post(notification)
            return
        }
        try {
            ServiceCompat.startForeground(
                this,
                MediaNotification.ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
            foreground = true
            MediaSessionHost.held()
        } catch (error: RuntimeException) {
            // Refused in the background, or a missing permission.
            if (foreground) post(notification) else stopSelf()
            MediaSessionHost.refused(error, lost = !foreground)
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) = MediaSessionHost.dismissed()

    override fun onDestroy() {
        MediaSessionHost.gone(this)
        super.onDestroy()
    }

    private fun post(notification: Notification) =
        getSystemService(NotificationManager::class.java)
            .notify(MediaNotification.ID, notification)
}
