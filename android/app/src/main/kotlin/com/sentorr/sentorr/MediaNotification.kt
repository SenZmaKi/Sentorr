package com.sentorr.sentorr

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.os.Build

/// The playback notification. From Android 13 the system draws its controls
/// from the session; older versions use the buttons given here.
object MediaNotification {
    // 3601 is the download service and 3602 the finished update.
    const val ID = 3603
    private const val CHANNEL = "sentorr_playback"

    fun build(
        context: Context,
        state: MediaState,
        session: PlayerMediaSession,
        artwork: Bitmap?,
    ): Notification {
        val actions = listOfNotNull(
            action(context, "previous", R.drawable.ic_pip_previous, "Previous")
                .takeIf { state.hasPrevious },
            if (state.wantsToPlay) {
                action(context, "pause", R.drawable.ic_pip_pause, "Pause")
            } else {
                action(context, "play", R.drawable.ic_pip_play, "Play")
            },
            action(context, "next", R.drawable.ic_pip_next, "Next")
                .takeIf { state.hasNext },
        )
        return builder(context)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(state.title)
            .setContentText(state.line)
            .setLargeIcon(artwork)
            .setContentIntent(session.activity)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
            .setOngoing(state.wantsToPlay)
            .setOnlyAlertOnce(true)
            .setActions(*actions.toTypedArray())
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.token)
                    .setShowActionsInCompactView(*actions.indices.toList().toIntArray()),
            )
            .build()
    }

    private fun builder(context: Context): Notification.Builder {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION")
            return Notification.Builder(context)
        }
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Playback", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Controls for what is playing."
                setShowBadge(false)
            },
        )
        return Notification.Builder(context, CHANNEL)
    }

    private fun action(context: Context, name: String, icon: Int, title: String) =
        Notification.Action.Builder(
            Icon.createWithResource(context, icon),
            title,
            PendingIntent.getService(
                context,
                0,
                Intent(context, MediaPlaybackService::class.java).setAction(name),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ),
        ).build()
}
