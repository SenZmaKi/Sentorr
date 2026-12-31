package com.sentorr.sentorr

import io.flutter.plugin.common.MethodCall

/// What the media session shows, as lib/player/media_session/state.dart
/// sends it. [device] names the paired device showing the picture; null
/// means this one.
data class MediaState(
    val title: String,
    val subtitle: String?,
    val status: String,
    val position: Long,
    val duration: Long?,
    val speed: Float,
    val hasNext: Boolean,
    val hasPrevious: Boolean,
    val device: String?,
    val volume: Int,
    val maxVolume: Int,
) {
    val playing get() = status == "playing"

    /// Buffering keeps Pause on offer: the viewer has asked for playback.
    val wantsToPlay get() = status != "paused"

    /// The device comes first, so a long episode title cannot cut it off.
    val line get() = listOfNotNull(device, subtitle).joinToString(" · ")

    companion object {
        fun from(call: MethodCall) = MediaState(
            title = call.argument<String>("title").orEmpty(),
            subtitle = call.argument("subtitle"),
            status = call.argument<String>("status") ?: "paused",
            position = call.argument<Number>("position")?.toLong() ?: 0,
            duration = call.argument<Number>("duration")?.toLong(),
            speed = call.argument<Number>("speed")?.toFloat() ?: 1f,
            hasNext = call.argument<Boolean>("hasNext") == true,
            hasPrevious = call.argument<Boolean>("hasPrevious") == true,
            device = call.argument("device"),
            volume = call.argument<Number>("volume")?.toInt() ?: 0,
            maxVolume = call.argument<Number>("maxVolume")?.toInt() ?: 100,
        )
    }
}
