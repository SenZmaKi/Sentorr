import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/ui/pages/player/credits_countdown.dart';

Duration s(int value) => Duration(seconds: value);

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
    expect(countdown.nextItemAt(segments, settings, s(125)), s(135));
    expect(countdown.nextItemAt(segments, settings, s(130)), s(135));
    // A paused playback position leaves the deadline unchanged.
    expect(countdown.nextItemAt(segments, settings, s(130)), s(135));
  });

  test('a seek into credits starts a full countdown', () {
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(segments, settings, s(20)), isNull);
    expect(countdown.nextItemAt(segments, settings, s(200)), s(210));
  });

  test('seeking forward within credits restarts the countdown', () {
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(segments, settings, s(100)), s(110));
    expect(countdown.nextItemAt(segments, settings, s(105)), s(110));
    expect(
      countdown.nextItemAt(segments, settings, s(200), seekGeneration: 1),
      s(210),
    );
  });

  test('a countdown stops when playback leaves a bounded credits segment', () {
    final bounded = EpisodeSegments({
      SegmentKind.credits: Segment(
        SegmentKind.credits,
        s(100),
        s(120),
        SkipSource.chapters,
      ),
      SegmentKind.postCredits: Segment(
        SegmentKind.postCredits,
        s(120),
        s(150),
        SkipSource.chapters,
      ),
    });
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(bounded, settings, s(115)), s(125));
    expect(countdown.nextItemAt(bounded, settings, s(120)), isNull);
    expect(countdown.nextItemAt(bounded, settings, s(125)), isNull);
  });

  test('post-credits bounds apply even when the credits end is unknown', () {
    final withScene = segments.withSegment(
      Segment(SegmentKind.postCredits, s(120), s(150), SkipSource.introDb),
    );
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(withScene, settings, s(115)), s(125));
    expect(countdown.nextItemAt(withScene, settings, s(125)), isNull);
  });

  test('rewinding out of credits resets the countdown', () {
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(segments, settings, s(100)), s(110));
    expect(countdown.nextItemAt(segments, settings, s(50)), isNull);
    expect(countdown.nextItemAt(segments, settings, s(100)), s(110));
    countdown.reset();
    expect(countdown.nextItemAt(segments, settings, s(120)), s(130));
  });

  test('hiding Up next cancels early advance and reopening starts fresh', () {
    final countdown = CreditsCountdown();
    expect(countdown.nextItemAt(segments, settings, s(100)), s(110));
    expect(
      countdown.nextItemAt(segments, settings, s(105), offered: false),
      isNull,
    );
    expect(
      countdown.nextItemAt(segments, settings, s(115), offered: false),
      isNull,
    );
    expect(countdown.nextItemAt(segments, settings, s(120)), s(130));
  });

  test('auto-play off clears the deadline and enabling it starts fresh', () {
    final countdown = CreditsCountdown();
    countdown.nextItemAt(segments, settings, s(100));
    expect(
      countdown.nextItemAt(
        segments,
        const SkipSettings(autoPlayNext: false),
        s(105),
      ),
      isNull,
    );
    expect(countdown.nextItemAt(segments, settings, s(120)), s(130));
  });
}
