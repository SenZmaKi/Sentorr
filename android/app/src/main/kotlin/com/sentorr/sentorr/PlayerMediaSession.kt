package com.sentorr.sentorr

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/// The system's view of playback: lock screen, headset buttons and, for
/// another device, the volume buttons.
class PlayerMediaSession(
    context: Context,
    private val onAction: (String, Any?) -> Unit,
) {
    private val session = MediaSession(context, "Sentorr")
    private var remote: RemoteVolume? = null
    private var shown: List<Any?>? = null

    val token: MediaSession.Token get() = session.sessionToken
    val controller: MediaController get() = session.controller
    val activity: PendingIntent? = launchIntent(context)?.let {
        PendingIntent.getActivity(
            context,
            0,
            it,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    init {
        // Android 7 only delivers buttons to sessions with these flags.
        @Suppress("DEPRECATION")
        session.setFlags(
            MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS,
        )
        session.setCallback(
            object : MediaSession.Callback() {
                override fun onPlay() = onAction("play", null)
                override fun onPause() = onAction("pause", null)
                override fun onStop() = onAction("stop", null)
                override fun onSkipToNext() = onAction("next", null)
                override fun onSkipToPrevious() = onAction("previous", null)
                override fun onSeekTo(pos: Long) = onAction("seek", pos)
            },
            Handler(Looper.getMainLooper()),
        )
        activity?.let(session::setSessionActivity)
        routeLocally()
    }

    fun update(state: MediaState, artwork: Bitmap?) {
        routeVolume(state)
        showMetadata(state, artwork)
        session.setPlaybackState(playbackState(state))
        if (!session.isActive) session.isActive = true
    }

    fun release() {
        session.isActive = false
        session.release()
    }

    private fun routeVolume(state: MediaState) {
        val device = state.device
        if (device == null) {
            if (remote != null) routeLocally()
            return
        }
        val current = remote
        if (current?.device == device && current.maxVolume == state.maxVolume) {
            current.show(state.volume)
            return
        }
        remote = RemoteVolume(device, state.maxVolume, state.volume) {
            onAction("volume", it)
        }.also(session::setPlaybackToRemote)
    }

    private fun routeLocally() {
        remote = null
        session.setPlaybackToLocal(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build(),
        )
    }

    /// Skipped while unchanged: Android copies the artwork every time.
    private fun showMetadata(state: MediaState, artwork: Bitmap?) {
        val next = listOf(state.title, state.line, state.duration, artwork)
        if (next == shown) return
        shown = next
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, state.title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, state.line)
                .apply {
                    state.duration?.let {
                        putLong(MediaMetadata.METADATA_KEY_DURATION, it)
                    }
                    artwork?.let {
                        putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it)
                    }
                }
                .build(),
        )
    }

    private fun playbackState(state: MediaState): PlaybackState {
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP
        if (state.duration != null) actions = actions or PlaybackState.ACTION_SEEK_TO
        if (state.hasNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        if (state.hasPrevious) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        val status = when (state.status) {
            "playing" -> PlaybackState.STATE_PLAYING
            "buffering" -> PlaybackState.STATE_BUFFERING
            else -> PlaybackState.STATE_PAUSED
        }
        return PlaybackState.Builder()
            .setActions(actions)
            // Android moves the position on by itself at this speed.
            .setState(
                status,
                state.position,
                if (state.playing) state.speed else 0f,
                SystemClock.elapsedRealtime(),
            )
            .build()
    }

    private fun launchIntent(context: Context): Intent? = context.packageManager.run {
        getLaunchIntentForPackage(context.packageName)
            ?: getLeanbackLaunchIntentForPackage(context.packageName)
    }?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
}
