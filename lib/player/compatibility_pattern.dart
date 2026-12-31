import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

final _log = Logger('sentorr.player.compatibility');

/// The six bars at the top of each bundled synthetic clip, in order.
const compatibilityBarColors = [
  0xffff0000,
  0xff00ff00,
  0xff0000ff,
  0xffffff00,
  0xffffffff,
  0xff000000,
];

enum PatternReadback { matched, incorrect, unavailable }

/// Checks the centers of all six bars in a native video screenshot. Tolerate
/// color matrix, range conversion and compression differences. A match only
/// certifies the sampled pixels, before Flutter's final texture composition.
bool compatibilityPatternMatches(Uint8List rgba, int width, int height) {
  if (width < 60 || height < 40 || rgba.length != width * height * 4) {
    return false;
  }
  final y = height ~/ 8;
  for (var bar = 0; bar < compatibilityBarColors.length; bar++) {
    final x = ((bar + .5) * width / compatibilityBarColors.length).floor();
    final sums = [0, 0, 0];
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final i = ((y + dy) * width + x + dx) * 4;
        for (var channel = 0; channel < 3; channel++) {
          sums[channel] += rgba[i + channel];
        }
      }
    }
    final expected = compatibilityBarColors[bar];
    for (var channel = 0; channel < 3; channel++) {
      final value = (expected >> (16 - channel * 8)) & 0xff;
      if ((sums[channel] / 25 - value).abs() > 70) return false;
    }
  }
  return true;
}

/// Some hardware outputs do not support native screenshots. This check is
/// optional evidence, so a failed capture leaves the visual choice to the user.
Future<PatternReadback> readCompatibilityPattern(Player player) async {
  try {
    final png = await player.screenshot(format: 'image/png');
    if (png == null || png.isEmpty) return PatternReadback.unavailable;
    final codec = await ui.instantiateImageCodec(png);
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return PatternReadback.unavailable;
        return compatibilityPatternMatches(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              image.width,
              image.height,
            )
            ? PatternReadback.matched
            : PatternReadback.incorrect;
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (error) {
    _log.info('Could not read back the test pattern: $error');
    return PatternReadback.unavailable;
  }
}
