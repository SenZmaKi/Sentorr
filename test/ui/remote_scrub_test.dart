import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/pages/player/remote_scrub.dart';

/// What the scrub sees of an engine.
class _Engine {
  _Engine({this.position = Duration.zero, required this.duration});

  Duration position, duration;
  bool seeking = false;
  final seeks = <Duration>[];

  late final scrub = RemoteScrub(
    position: () => position,
    duration: () => duration,
    seeking: () => seeking,
    onSeek: seeks.add,
  );
}

const _hour = Duration(hours: 1);
Duration _s(int seconds) => Duration(seconds: seconds);

/// Holds a key [direction] for [steps] paced steps.
Future<void> _hold(
  WidgetTester tester,
  RemoteScrub scrub,
  int direction,
  int steps,
) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(RemoteScrub.pace);
    scrub.press(direction, repeat: true);
  }
}

void main() {
  final made = <_Engine>[];
  _Engine make({Duration position = Duration.zero, Duration duration = _hour}) {
    final engine = _Engine(position: position, duration: duration);
    made.add(engine);
    return engine;
  }

  // Under a widget tester for its clock.
  void scrubTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        for (final engine in made) {
          engine.scrub.dispose();
        }
        made.clear();
      });

  scrubTest('presses add up to one seek, after the last of them', (
    tester,
  ) async {
    final e = make(position: _s(600));
    for (var i = 0; i < 4; i++) {
      e.scrub.press(1);
      await tester.pump(const Duration(milliseconds: 500));
    }
    e.scrub.press(-1);
    expect(e.scrub.target, _s(630));
    expect(e.seeks, isEmpty);
    await tester.pump(RemoteScrub.settle);
    expect(e.seeks, [_s(630)]);
    await tester.pump(const Duration(seconds: 10));
    expect(e.seeks, hasLength(1));
  });

  scrubTest('committing seeks at once, and only once', (tester) async {
    final e = make();
    e.scrub.press(1);
    e.scrub.commit();
    e.scrub.commit();
    expect(e.seeks, [_s(10)]);
    await tester.pump(const Duration(seconds: 5));
    expect(e.seeks, hasLength(1));
  });

  scrubTest('cancelling leaves playback alone', (tester) async {
    final e = make(position: _s(100));
    e.scrub.press(1);
    e.scrub.cancel();
    expect(e.scrub.active, isFalse);
    expect(e.scrub.shown, isNull);
    // The key is still down.
    expect(e.scrub.press(1, repeat: true), isTrue);
    expect(e.scrub.active, isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(e.seeks, isEmpty);
  });

  scrubTest('holding speeds up in steps, with one seek', (tester) async {
    final e = make(duration: const Duration(hours: 3));
    e.scrub.press(1);
    final strides = <int>[];
    var before = e.scrub.target!;
    for (var i = 0; i < 45; i++) {
      await _hold(tester, e.scrub, 1, 1);
      strides.add((e.scrub.target! - before).inSeconds);
      before = e.scrub.target!;
    }
    expect(strides.toSet().toList(), [10, 20, 30, 60]);
    expect(strides, [...strides]..sort());
    expect(e.seeks, isEmpty);
    await tester.pump(RemoteScrub.settle);
    expect(e.seeks, [before]);

    // A new press starts gently again.
    e.scrub.press(1);
    expect(e.scrub.target, before + _s(10));
  });

  scrubTest('a key repeating very fast moves no faster', (tester) async {
    final e = make();
    e.scrub.press(1);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 1));
      e.scrub.press(1, repeat: true);
    }
    expect(e.scrub.target, lessThanOrEqualTo(_s(20)));
  });

  scrubTest('a hold outlasting the settling time does not seek midway', (
    tester,
  ) async {
    final e = make();
    e.scrub.press(1);
    await _hold(tester, e.scrub, 1, 30);
    expect(e.seeks, isEmpty);
  });

  scrubTest('it stops at both ends', (tester) async {
    final e = make(position: _s(15));
    e.scrub.press(-1);
    await _hold(tester, e.scrub, -1, 5);
    expect(e.scrub.target, Duration.zero);
    e.scrub.commit();
    e.position = _hour - _s(5);
    await tester.pump(const Duration(seconds: 3));
    e.scrub.press(1);
    await _hold(tester, e.scrub, 1, 5);
    expect(e.scrub.target, _hour);
    // And comes back from there at once.
    e.scrub.press(-1);
    expect(e.scrub.target, _hour - _s(10));
  });

  scrubTest('a short video is not crossed in a few steps', (tester) async {
    final e = make(duration: _s(300));
    e.scrub.press(1);
    await _hold(tester, e.scrub, 1, 25);
    expect(e.scrub.target, _s(260));
  });

  scrubTest('without a known duration nothing happens', (tester) async {
    final e = make(duration: Duration.zero);
    expect(e.scrub.press(1), isFalse);
    expect(e.scrub.press(1, repeat: true), isFalse);
    e.scrub.commit();
    await tester.pump(const Duration(seconds: 5));
    expect(e.scrub.active, isFalse);
    expect(e.seeks, isEmpty);
  });

  scrubTest('a duration that goes away ends the scrub', (tester) async {
    final e = make();
    e.scrub.press(1);
    e.duration = Duration.zero;
    expect(e.scrub.press(1), isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(e.seeks, isEmpty);
  });

  scrubTest('the landing shows until playback is there', (tester) async {
    final e = make(position: _s(100));
    e.scrub.press(1);
    e.seeking = true;
    e.scrub.commit();
    expect(e.scrub.shown, _s(110));
    await tester.pump(const Duration(seconds: 7));
    expect(e.scrub.shown, _s(110));
    // Scrubbing on starts from there, not from the old position.
    e.scrub.press(1);
    expect(e.scrub.target, _s(120));
    e.scrub.commit();
    e.position = _s(120);
    expect(e.scrub.shown, isNull);
  });

  scrubTest('a landing that never arrives gives way', (tester) async {
    final e = make(position: _s(100));
    e.scrub.press(1);
    e.scrub.commit();
    await tester.pump(const Duration(seconds: 3));
    expect(e.scrub.shown, isNull);
  });

  scrubTest('another video forgets the scrub', (tester) async {
    final e = make();
    e.scrub.press(1);
    e.scrub.reset();
    await tester.pump(const Duration(seconds: 5));
    expect(e.seeks, isEmpty);
    expect(e.scrub.shown, isNull);
  });
}
