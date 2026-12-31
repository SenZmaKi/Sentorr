import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/compatibility_pattern.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/compatibility_probe_cleanup.dart';
import 'package:sentorr/settings/video_compatibility.dart';

const auto = VideoCompatibility();
const software = VideoCompatibility(decoder: VideoDecoderMode.software);
const direct = VideoCompatibility(
  decoder: VideoDecoderMode.hardware,
  renderer: VideoRendererMode.directSurface,
);

CompatibilityResult result(
  VideoCompatibility config, {
  int order = 0,
  bool hardware = false,
  int? drops = 0,
  bool mismatch = false,
}) => CompatibilityResult(
  config: config,
  order: order,
  hardware: hardware,
  droppedFrames: drops,
  patternMismatch: mismatch,
);

class _PendingPlatform extends PlatformPlayer {
  _PendingPlatform() : super(configuration: const PlayerConfiguration()) {
    isVideoControllerAttached = true;
  }

  bool disposeCalled = false;

  @override
  Future<void> dispose() async {
    disposeCalled = true;
    await super.dispose();
  }
}

void main() {
  test('a frame lost to jitter does not outrank the preferred order', () {
    CompatibilityResult played(int order, int drops) => CompatibilityResult(
      config: const VideoCompatibility(),
      order: order,
      hardware: true,
      droppedFrames: drops,
      patternMismatch: false,
    );
    expect(CompatibilityResult.compare(played(0, 1), played(1, 0)), isNegative);
    expect(CompatibilityResult.compare(played(0, 9), played(1, 5)), isPositive);
  });

  test(
    'does not invoke native disposal while either initialization is pending',
    () async {
      final platform = _PendingPlatform();
      final player = Player(platformPlayer: platform);
      final cleaning = disposeCompatibilityTestPlayer(player);
      expect(compatibilityPlayerInitializing(player), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(platform.disposeCalled, isFalse);
      platform.completer.complete();
      await Future<void>.delayed(Duration.zero);
      expect(compatibilityPlayerInitializing(player), isTrue);
      expect(platform.disposeCalled, isFalse);
      platform.videoControllerCompleter.complete();
      await cleaning;
      expect(compatibilityPlayerInitializing(player), isFalse);
      expect(platform.disposeCalled, isTrue);
    },
  );

  test('prefers confirmed hardware despite incidental short-clip drops', () {
    final candidates = [
      result(software),
      result(auto, hardware: true, drops: 2),
    ]..sort(CompatibilityResult.compare);
    expect(candidates.first.config, auto);
  });

  test('known corruption and sustained drops rank below smooth software', () {
    final candidates = [
      result(auto, hardware: true, mismatch: true),
      result(direct, hardware: true, drops: 20),
      result(software),
    ]..sort(CompatibilityResult.compare);
    expect(candidates.first.config, software);
  });

  test('does not treat unavailable counters as better than measured zero', () {
    final candidates = [
      result(direct, hardware: true, drops: null),
      result(auto, hardware: true, drops: 1),
    ]..sort(CompatibilityResult.compare);
    expect(candidates.first.config, auto);
  });

  test('keeps the preferred native configuration for equivalent results', () {
    final candidates = [
      result(direct, hardware: true, order: 2),
      result(auto, hardware: true, order: 0),
    ]..sort(CompatibilityResult.compare);
    expect(candidates.first.config, auto);
  });

  test('recognizes the six solid bars and rejects chroma corruption', () {
    const width = 60, height = 40;
    final rgba = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final color = compatibilityBarColors[x ~/ 10];
        final i = (y * width + x) * 4;
        rgba[i] = (color >> 16) & 0xff;
        rgba[i + 1] = (color >> 8) & 0xff;
        rgba[i + 2] = color & 0xff;
        rgba[i + 3] = 0xff;
      }
    }
    expect(compatibilityPatternMatches(rgba, width, height), isTrue);
    for (var i = 0; i < rgba.length; i += 4) {
      rgba[i] = 0;
      rgba[i + 1] = 255;
      rgba[i + 2] = 0;
    }
    expect(compatibilityPatternMatches(rgba, width, height), isFalse);
    expect(compatibilityPatternMatches(Uint8List(3), width, height), isFalse);
  });
}
