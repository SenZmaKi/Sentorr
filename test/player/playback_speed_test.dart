import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/playback_speed.dart';

void main() {
  test('fine steps land on exact hundredths across the whole range', () {
    var speed = 0.25;
    final passed = [speed];
    for (double? next; (next = PlaybackSpeed.step(speed, 1)) != null;) {
      passed.add(speed = next!);
    }
    expect(passed, [for (var h = 25; h <= 200; h += 5) h / 100]);
    for (double? next; (next = PlaybackSpeed.step(speed, -1)) != null;) {
      speed = next!;
    }
    expect(speed, 0.25);
  });

  test('preset steps go to the nearest one that way', () {
    expect(PlaybackSpeed.preset(1, 1), 1.25);
    expect(PlaybackSpeed.preset(1, -1), 0.75);
    expect(PlaybackSpeed.preset(1.1, 1), 1.25);
    expect(PlaybackSpeed.preset(1.1, -1), 1);
    expect(PlaybackSpeed.preset(1.95, 1), 2);
    expect(PlaybackSpeed.preset(2, 1), 2);
    expect(PlaybackSpeed.preset(0.25, -1), 0.25);
  });

  test('labels never show drift', () {
    expect(PlaybackSpeed.label(1.0500000000000003), '1.05×');
    expect(PlaybackSpeed.label(1.1), '1.1×');
    expect(PlaybackSpeed.label(2), '2×');
    expect(PlaybackSpeed.amount(1.1), '1.10×');
    expect(PlaybackSpeed.isPreset(1.05), isFalse);
    expect(PlaybackSpeed.isPreset(1.25), isTrue);
  });
}
