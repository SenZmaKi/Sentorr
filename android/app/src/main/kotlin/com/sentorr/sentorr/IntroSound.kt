package com.sentorr.sentorr

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Plays the launch intro's short sound, at the device's media volume. */
class IntroSound(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "sentorr/intro")
    private var player: MediaPlayer? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> result.success(play())
                "stop" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun play(): Boolean {
        stop()
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        // Leave whatever another app is playing alone.
        if (audio.isMusicActive) return false
        // Media volume ignores a phone's silent switch; an app opening should not.
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return false
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        player = MediaPlayer.create(
            context, R.raw.intro, attributes, audio.generateAudioSessionId(),
        )?.apply {
            setOnCompletionListener { stop() }
            start()
        }
        return player != null
    }

    private fun stop() {
        player?.release()
        player = null
    }

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
    }
}
