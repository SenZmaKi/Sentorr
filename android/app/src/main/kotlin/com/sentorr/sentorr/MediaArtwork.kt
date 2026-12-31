package com.sentorr.sentorr

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.util.Log
import java.util.concurrent.Executors

/// Decodes artwork off the main thread, which also draws the app.
class MediaArtwork(private val onLoaded: () -> Unit) {
    private companion object {
        // Posters are far larger than any lock screen shows.
        const val LONGEST_SIDE = 640
    }

    private val main = Handler(Looper.getMainLooper())
    private val decoder = Executors.newSingleThreadExecutor()
    private var request = 0

    var image: Bitmap? = null
        private set

    fun load(bytes: ByteArray?) {
        val id = ++request
        if (bytes == null) {
            image = null
            return
        }
        decoder.execute {
            val decoded = decode(bytes)
            if (decoded == null) Log.w("SentorrMediaSession", "Could not decode the artwork")
            main.post {
                if (id != request) return@post
                image = decoded
                onLoaded()
            }
        }
    }

    fun clear() = load(null)

    private fun decode(bytes: ByteArray): Bitmap? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        val longest = maxOf(options.outWidth, options.outHeight)
        options.inJustDecodeBounds = false
        options.inSampleSize = 1
        while (longest / (options.inSampleSize * 2) >= LONGEST_SIDE) options.inSampleSize *= 2
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }
}
