import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/video_compatibility.dart';
import 'package:sentorr/settings/streaming_settings.dart';

/// Opens formats back to back in one player and checks that each starts in
/// its own decoder, without passing through the previous one, and at the
/// requested position. HEVC's depth is unknown without a release name, so
/// 10-bit then starts as HEVC and moves over once mpv reports it.
Future<void> verifyVideoFormats() async {
  const software = VideoCompatibility(decoder: VideoDecoderMode.software);
  const copyBack = VideoCompatibility(decoder: VideoDecoderMode.copyBack);
  final settings = const StreamingSettings()
      .withVideoCompatibility(VideoFormat.hevc, software)
      .withVideoCompatibility(VideoFormat.hevc10, copyBack)
      .withVideoCompatibility(VideoFormat.av1, software);
  String? releaseName;
  final player = Player(configuration: const PlayerConfiguration(muted: true));
  final controller = VideoCompatibilityController(
    player,
    settings.videoCompatibility,
    preferred: settings.videoCompatibilityFor,
    releaseName: () => releaseName,
  );
  runApp(
    MaterialApp(
      home: Video(controller: controller.video, controls: NoVideoControls),
    ),
  );
  await controller.ready.timeout(const Duration(seconds: 20));
  final native = player.platform as NativePlayer;

  Future<void> check(
    CompatibilityClip clip,
    bool Function(List<String> decoders) expected, {
    String? release,
  }) async {
    releaseName = release;
    await player.open(
      Media(clip.uri, start: const Duration(milliseconds: 1000)),
    );
    final decoders = <String>[];
    var first = Duration.zero;
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(milliseconds: 1900)) {
      final decoder = await native.getProperty('hwdec-current');
      if (decoder.isNotEmpty &&
          (decoders.isEmpty || decoders.last != decoder)) {
        decoders.add(decoder);
      }
      if (first == Duration.zero) first = player.state.position;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final width = await native.getProperty('video-out-params/w');
    print(
      'FORMAT_SMOKE ${clip.name} as ${controller.format?.name} '
      'config=${controller.selected.label} decoders=$decoders '
      'start=$first width=$width',
    );
    if (controller.format != clip.format ||
        controller.selected !=
            settings.videoCompatibilityFor(clip.format).normalized() ||
        controller.usingFallback ||
        !expected(decoders) ||
        first < const Duration(milliseconds: 900) ||
        width != '1920') {
      throw StateError('${clip.label} did not get its own configuration');
    }
  }

  bool only(List<String> seen, bool Function(String) test) =>
      seen.isNotEmpty && seen.every(test);
  bool copying(String decoder) => decoder.endsWith('-copy');
  bool inSoftware(String decoder) => decoder == 'no';
  for (var round = 0; round < 3; round++) {
    await check(CompatibilityClip.h264, (seen) => seen.isNotEmpty);
    await check(CompatibilityClip.hevc, (seen) => only(seen, inSoftware));
    await check(
      CompatibilityClip.main10,
      (seen) => only(seen, copying),
      release: 'Film.2024.10bit.x265',
    );
    await check(CompatibilityClip.av1, (seen) => only(seen, inSoftware));
    await check(CompatibilityClip.vp9, (seen) => seen.isNotEmpty);
    await check(CompatibilityClip.main10, (seen) => copying(seen.last));
  }
  await controller.dispose();
  await player.dispose();
  print('FORMAT_READY');
}

/// Android only: a video Direct surface cannot play falls back to GPU on its
/// own, and the next one returns to Direct surface.
Future<void> verifyDirectSurfaceFallback(String uri) async {
  const direct = VideoCompatibility(
    decoder: VideoDecoderMode.hardware,
    renderer: VideoRendererMode.directSurface,
  );
  final player = Player(configuration: const PlayerConfiguration(muted: true));
  final controller = VideoCompatibilityController(
    player,
    direct,
    preferred: (_) => direct,
  );
  runApp(
    MaterialApp(
      home: Video(controller: controller.video, controls: NoVideoControls),
    ),
  );
  await controller.ready.timeout(const Duration(seconds: 20));
  final native = player.platform as NativePlayer;
  Future<void> check(String uri, {required bool fallback}) async {
    await player.open(Media(uri));
    await Future<void>.delayed(const Duration(milliseconds: 3500));
    final vo = await native.getProperty('current-vo');
    final decoder = await native.getProperty('hwdec-current');
    final width = await native.getProperty('video-out-params/w');
    print(
      'FALLBACK_SMOKE ${uri.split('/').last} vo=$vo decoder=$decoder '
      'width=$width fallback=${controller.usingFallback} '
      'position=${player.state.position}',
    );
    if (controller.usingFallback != fallback ||
        vo != (fallback ? 'gpu' : 'mediacodec_embed') ||
        (int.tryParse(width) ?? 0) <= 0 ||
        player.state.position < const Duration(milliseconds: 500)) {
      throw StateError('Direct surface fallback did not work for $uri');
    }
  }

  await check(CompatibilityClip.h264.uri, fallback: false);
  await check(uri, fallback: true);
  await check(CompatibilityClip.main10.uri, fallback: false);
  await check(uri, fallback: true);
  await check(CompatibilityClip.h264.uri, fallback: false);
  await controller.dispose();
  await player.dispose();
  print('FALLBACK_READY');
}
