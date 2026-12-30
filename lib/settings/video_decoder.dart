/// Video decoder and output mode passed to libmpv (`hwdec` / `vo`).
///
/// On some Android TV devices (especially MediaTek SoCs), libmpv's `vo=gpu`
/// OpenGL ES path produces stride/chroma corruption even under software
/// decoding. Using `vo=mediacodec_embed` with `hwdec=mediacodec` bypasses
/// `vo=gpu` and renders directly to the Android Surface.
enum VideoDecoderMode {
  /// Default for the platform (`mediacodec_embed` on Android TV; mpv default elsewhere).
  auto('Auto'),

  /// Direct Android Surface embedding (`vo=mediacodec_embed`, `hwdec=mediacodec`).
  mediacodecEmbed('MediaCodec embed'),

  /// Android MediaCodec via OpenGL ES (`vo=gpu`, `hwdec=mediacodec`).
  mediacodec('MediaCodec (GPU)'),

  /// Android MediaCodec frame-copy via OpenGL ES (`vo=gpu`, `hwdec=mediacodec-copy`).
  mediacodecCopy('MediaCodec copy'),

  /// CPU software decoding via OpenGL ES (`vo=gpu`, `hwdec=no`).
  software('Software');

  const VideoDecoderMode(this.label);

  final String label;

  /// The libmpv `hwdec` property value for this mode.
  String hwdecValue({bool isAndroidTv = false}) => switch (this) {
    VideoDecoderMode.auto => isAndroidTv ? 'mediacodec' : 'auto',
    VideoDecoderMode.mediacodecEmbed => 'mediacodec',
    VideoDecoderMode.mediacodec => 'mediacodec',
    VideoDecoderMode.mediacodecCopy => 'mediacodec-copy',
    VideoDecoderMode.software => 'no',
  };

  /// The Android `VideoControllerConfiguration.vo` value for this mode.
  /// Returns `null` when the platform default should be kept.
  String? androidVoValue({bool isAndroidTv = false}) => switch (this) {
    VideoDecoderMode.auto => isAndroidTv ? 'mediacodec_embed' : null,
    VideoDecoderMode.mediacodecEmbed => 'mediacodec_embed',
    VideoDecoderMode.mediacodec => 'gpu',
    VideoDecoderMode.mediacodecCopy => 'gpu',
    VideoDecoderMode.software => 'gpu',
  };

  /// The next mode in the cycle, useful for quick A/B testing on a TV remote.
  VideoDecoderMode get next {
    final values = VideoDecoderMode.values;
    return values[(index + 1) % values.length];
  }
}
