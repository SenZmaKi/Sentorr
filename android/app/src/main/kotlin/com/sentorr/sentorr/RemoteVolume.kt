package com.sentorr.sentorr

import android.media.AudioManager
import android.media.VolumeProvider

/// The other device's volume, driven by this phone's buttons and slider.
class RemoteVolume(
    val device: String,
    max: Int,
    current: Int,
    private val onChanged: (Int) -> Unit,
) : VolumeProvider(VOLUME_CONTROL_ABSOLUTE, max, current.coerceIn(0, max)) {
    private companion object {
        // One percent a press would need twenty presses to be noticed.
        const val STEP = 5
    }

    fun show(volume: Int) {
        val level = volume.coerceIn(0, maxVolume)
        if (level != currentVolume) currentVolume = level
    }

    override fun onSetVolumeTo(volume: Int) = change(volume)

    override fun onAdjustVolume(direction: Int) {
        when (direction) {
            AudioManager.ADJUST_RAISE -> change(currentVolume + STEP)
            AudioManager.ADJUST_LOWER -> change(currentVolume - STEP)
        }
    }

    /// Moves on the press, so held buttons add up before the device answers.
    /// Its next level corrects this one.
    private fun change(volume: Int) {
        val level = volume.coerceIn(0, maxVolume)
        currentVolume = level
        onChanged(level)
    }
}
