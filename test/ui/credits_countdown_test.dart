import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/ui/pages/player/credits_countdown.dart';

Duration s(int value) => Duration(seconds: value);

Duration? nextItemAt(
  CreditsCountdown countdown,
  EpisodeSegments segments,
  SkipSettings settings,
  Duration position, {
  int duration = 300,
  int seekGeneration = 0,
  bool offered = true,
}) => countdown.nextItemAt(
  segments,
  settings,
  position,
  duration: s(duration),
  seekGeneration: seekGeneration,
  offered: offered,
);

void main() {
  final segments = EpisodeSegments({
    SegmentKind.credits: Segment(
      SegmentKind.credits,
      s(100),
      null,
      SkipSource.video,
    ),
  });
  const settings = SkipSettings();

  test('late frame detection gives ten seconds to dismiss', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(125)), s(135));
    expect(nextItemAt(countdown, segments, settings, s(130)), s(135));
    // A paused playback position leaves the deadline unchanged.
    expect(nextItemAt(countdown, segments, settings, s(130)), s(135));
  });

  test('a seek into credits starts a full countdown', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(20)), isNull);
    expect(nextItemAt(countdown, segments, settings, s(200)), s(210));
  });

  test('seeking forward within credits restarts the countdown', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(100)), s(110));
    expect(nextItemAt(countdown, segments, settings, s(105)), s(110));
    expect(
      nextItemAt(countdown, segments, settings, s(200), seekGeneration: 1),
      s(210),
    );
  });

  EpisodeSegments bounded(int end) => EpisodeSegments({
    SegmentKind.credits: Segment(
      SegmentKind.credits,
      s(100),
      s(end),
      SkipSource.chapters,
    ),
  });

  test('credits ending just before the file still advance', () {
    final countdown = CreditsCountdown();
    expect(
      nextItemAt(countdown, bounded(120), settings, s(100), duration: 130),
      s(110),
    );
    expect(
      nextItemAt(countdown, bounded(120), settings, s(120), duration: 130),
      isNull,
    );
  });

  test('credits with more of the episode after them never count down', () {
    final countdown = CreditsCountdown();
    for (final at in [100, 105, 110, 119, 120, 140]) {
      expect(
        nextItemAt(countdown, bounded(120), settings, s(at), duration: 150),
        isNull,
      );
    }
  });

  test('a known scene holds the countdown when the credits end is unknown', () {
    final withScene = segments.withSegment(
      Segment(SegmentKind.postCredits, s(120), s(125), SkipSource.introDb),
    );
    final countdown = CreditsCountdown();
    for (final at in [100, 110, 119, 120, 124]) {
      expect(nextItemAt(countdown, withScene, settings, s(at)), isNull);
    }
  });

  test('learning of a scene cancels a running countdown', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(100)), s(110));
    final withScene = segments.withSegment(
      Segment(SegmentKind.postCredits, s(200), s(250), SkipSource.introDb),
    );
    expect(nextItemAt(countdown, withScene, settings, s(105)), isNull);
  });

  test('rewinding out of credits resets the countdown', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(100)), s(110));
    expect(nextItemAt(countdown, segments, settings, s(50)), isNull);
    expect(nextItemAt(countdown, segments, settings, s(100)), s(110));
    countdown.reset();
    expect(nextItemAt(countdown, segments, settings, s(120)), s(130));
  });

  test('hiding Up next cancels early advance and reopening starts fresh', () {
    final countdown = CreditsCountdown();
    expect(nextItemAt(countdown, segments, settings, s(100)), s(110));
    expect(
      nextItemAt(countdown, segments, settings, s(105), offered: false),
      isNull,
    );
    expect(
      nextItemAt(countdown, segments, settings, s(115), offered: false),
      isNull,
    );
    expect(nextItemAt(countdown, segments, settings, s(120)), s(130));
  });

  test('auto-play off clears the deadline and enabling it starts fresh', () {
    final countdown = CreditsCountdown();
    nextItemAt(countdown, segments, settings, s(100));
    expect(
      nextItemAt(
        countdown,
        segments,
        const SkipSettings(autoPlayNext: false),
        s(105),
      ),
      isNull,
    );
    expect(nextItemAt(countdown, segments, settings, s(120)), s(130));
  });
}
