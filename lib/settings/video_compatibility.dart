import 'package:flutter/foundation.dart';

import '../shared/android_tv.dart' as device;
import 'json.dart';

/// How mpv decodes video frames. Auto preserves the platform's default.
enum VideoDecoderMode {
  auto('Auto'),
  hardware('Hardware'),
  copyBack('Hardware copy'),
  software('Software');

  const VideoDecoderMode(this.label);
  final String label;
}

/// How decoded video reaches the app's display surface.
enum VideoRendererMode {
  auto('Auto'),
  gpu('GPU'),
  directSurface('Direct surface');

  const VideoRendererMode(this.label);
  final String label;
}

/// [mode]'s label, saying in brackets what Auto comes down to.
String autoLabel(String mode, bool isAuto, String? actual) =>
    isAuto && actual != null ? '$mode ($actual)' : mode;

@immutable
class VideoNativeConfiguration {
  const VideoNativeConfiguration({required this.hwdec, required this.vo});

  /// Null leaves MediaKit's device-specific hardware decoding default in place.
  final String? hwdec;
  final String vo;

  /// Used when explicitly restoring the default on a running player.
  String effectiveHwdec([TargetPlatform? platform]) =>
      hwdec ??
      ((platform ?? defaultTargetPlatform) == TargetPlatform.android
          ? 'auto-safe'
          : 'auto');

  static const directSurface = 'mediacodec_embed';

  bool get isDirect => vo == directSurface;

  /// Whether mpv can filter the frames. MediaCodec's stay in Android's own
  /// surfaces unless copied back, on Direct surface and with GPU alike.
  bool get canDeinterlace => hwdec != 'mediacodec';

  VideoRendererMode get renderer =>
      isDirect ? VideoRendererMode.directSurface : VideoRendererMode.gpu;

  /// The decoding this asks for. A video the hardware cannot decode still
  /// plays in software. Android's automatic choice copies frames back.
  VideoDecoderMode decoder([TargetPlatform? platform]) =>
      switch (effectiveHwdec(platform)) {
        'auto-safe' => VideoDecoderMode.copyBack,
        final name => decoderModeOf(name) ?? VideoDecoderMode.hardware,
      };
}

/// The mode behind mpv's decoder [name]; null before one is known.
VideoDecoderMode? decoderModeOf(String name) => switch (name.trim()) {
  '' => null,
  'no' => VideoDecoderMode.software,
  final copy when copy.endsWith('-copy') => VideoDecoderMode.copyBack,
  _ => VideoDecoderMode.hardware,
};

/// The preferred decoder and renderer on this installation. The underlying
/// codecs and renderers differ by platform, so settings store stable modes.
@immutable
class VideoCompatibility {
  const VideoCompatibility({
    this.decoder = VideoDecoderMode.auto,
    this.renderer = VideoRendererMode.auto,
  });

  final VideoDecoderMode decoder;
  final VideoRendererMode renderer;

  String get label => renderer == VideoRendererMode.auto
      ? decoder.label
      : '${decoder.label} · ${renderer.label}';

  /// [label] with what each Auto aims for on this device.
  String get detailedLabel {
    final native = resolve();
    final decoded = autoLabel(
      decoder.label,
      decoder == VideoDecoderMode.auto,
      native.decoder().label,
    );
    return renderer == VideoRendererMode.auto
        ? decoded
        : '$decoded · ${renderer.label}';
  }

  static List<VideoRendererMode> renderers({TargetPlatform? platform}) =>
      (platform ?? defaultTargetPlatform) == TargetPlatform.android
      ? VideoRendererMode.values
      : const [VideoRendererMode.auto];

  static List<VideoDecoderMode> decoders({
    TargetPlatform? platform,
    VideoRendererMode renderer = VideoRendererMode.auto,
  }) {
    final target = platform ?? defaultTargetPlatform;
    if (target == TargetPlatform.android &&
        renderer == VideoRendererMode.directSurface) {
      return const [VideoDecoderMode.auto, VideoDecoderMode.hardware];
    }
    // Linux has several hardware decoding APIs, so mpv's Auto discovers the
    // usable one. A separate Hardware choice would be exactly the same mode.
    return [
      VideoDecoderMode.auto,
      if (target != TargetPlatform.linux && target != TargetPlatform.fuchsia)
        VideoDecoderMode.hardware,
      VideoDecoderMode.copyBack,
      VideoDecoderMode.software,
    ];
  }

  /// Direct Surface needs MediaCodec frames from hardware decoding. Selecting
  /// it adjusts an incompatible decoder; selecting a different decoder exits
  /// Direct Surface so the new decoder can take effect.
  VideoCompatibility copyWith({
    VideoDecoderMode? decoder,
    VideoRendererMode? renderer,
  }) {
    var nextDecoder = decoder ?? this.decoder;
    var nextRenderer = renderer ?? this.renderer;
    if (nextRenderer == VideoRendererMode.directSurface &&
        !_directCompatible(nextDecoder)) {
      if (renderer != null) {
        nextDecoder = VideoDecoderMode.hardware;
      } else {
        nextRenderer = VideoRendererMode.auto;
      }
    }
    return VideoCompatibility(decoder: nextDecoder, renderer: nextRenderer);
  }

  /// Resolves preferences restored on a different platform and malformed
  /// combinations from earlier settings versions.
  VideoCompatibility normalized({TargetPlatform? platform}) {
    final nextRenderer = renderers(platform: platform).contains(renderer)
        ? renderer
        : VideoRendererMode.auto;
    final adjusted = copyWith(renderer: nextRenderer);
    return decoders(
          platform: platform,
          renderer: nextRenderer,
        ).contains(adjusted.decoder)
        ? adjusted
        : adjusted.copyWith(decoder: VideoDecoderMode.auto);
  }

  /// On Android TV, Auto displays through Direct surface: several TV chips
  /// corrupt video drawn by mpv's GPU output, whichever decoder is used.
  VideoNativeConfiguration resolve({TargetPlatform? platform, bool? tv}) {
    final target = platform ?? defaultTargetPlatform;
    final settings = normalized(platform: target);
    final android = target == TargetPlatform.android;
    final direct =
        settings.renderer == VideoRendererMode.directSurface ||
        (android &&
            (tv ?? device.isAndroidTv) &&
            settings.renderer == VideoRendererMode.auto &&
            _directCompatible(settings.decoder));
    if (direct) {
      return const VideoNativeConfiguration(
        vo: VideoNativeConfiguration.directSurface,
        hwdec: 'mediacodec',
      );
    }
    return VideoNativeConfiguration(
      // Desktop MediaKit embeds the libmpv render API in a Flutter texture.
      // Selecting mpv's window-owning GPU output would bypass that texture.
      vo: android ? 'gpu' : 'libmpv',
      hwdec: switch (settings.decoder) {
        VideoDecoderMode.auto => null,
        VideoDecoderMode.hardware => switch (target) {
          TargetPlatform.android => 'mediacodec',
          TargetPlatform.windows => 'd3d11va',
          TargetPlatform.macOS || TargetPlatform.iOS => 'videotoolbox',
          _ => 'auto',
        },
        VideoDecoderMode.copyBack => android ? 'mediacodec-copy' : 'auto-copy',
        VideoDecoderMode.software => 'no',
      },
    );
  }

  /// Distinct native configurations for the local compatibility test. Auto
  /// stays first, and software decoding is the last candidate on all devices.
  static List<VideoCompatibility> candidates({
    TargetPlatform? platform,
    bool? tv,
  }) {
    final target = platform ?? defaultTargetPlatform;
    final configurations = [
      const VideoCompatibility(),
      const VideoCompatibility(decoder: VideoDecoderMode.hardware),
      if (target == TargetPlatform.android) ...const [
        VideoCompatibility(
          decoder: VideoDecoderMode.hardware,
          renderer: VideoRendererMode.gpu,
        ),
        VideoCompatibility(
          decoder: VideoDecoderMode.hardware,
          renderer: VideoRendererMode.directSurface,
        ),
      ],
      const VideoCompatibility(decoder: VideoDecoderMode.copyBack),
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    ];
    final seen = <(String, String)>{};
    final candidates = <VideoCompatibility>[];
    for (final config in configurations) {
      final native = config.resolve(platform: target, tv: tv);
      if (seen.add((native.vo, native.effectiveHwdec(target)))) {
        candidates.add(config);
      }
    }
    return candidates;
  }

  static bool _directCompatible(VideoDecoderMode mode) =>
      mode == VideoDecoderMode.auto || mode == VideoDecoderMode.hardware;

  factory VideoCompatibility.fromJson(Object? value) {
    final json = jsonObject(value);
    final decoder = jsonEnum(
      VideoDecoderMode.values,
      json['decoder'],
      VideoDecoderMode.auto,
    );
    final renderer = jsonEnum(
      VideoRendererMode.values,
      json['renderer'],
      VideoRendererMode.auto,
    );
    return VideoCompatibility(
      decoder: decoder,
      renderer: renderer,
    ).copyWith(renderer: renderer);
  }

  Map<String, dynamic> toJson() => {
    'decoder': decoder.name,
    'renderer': renderer.name,
  };

  @override
  bool operator ==(Object other) =>
      other is VideoCompatibility &&
      decoder == other.decoder &&
      renderer == other.renderer;

  @override
  int get hashCode => Object.hash(decoder, renderer);
}
