import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/models.dart';

Duration s(int seconds) => Duration(seconds: seconds);

Segment seg(SegmentKind kind, int start, int? end) =>
    Segment(kind, s(start), end == null ? null : s(end), SkipSource.chapters);

void main() {
  const credits = SegmentKind.credits, scene = SegmentKind.postCredits;

  test('credits around a mid-credits scene resume, then run out', () {
    final segments = EpisodeSegments(
      {credits: seg(credits, 100, 120), scene: seg(scene, 120, 150)},
      [seg(credits, 150, 200)],
    );
    expect(segments.resumesAfterCredits(s(110), s(205)), s(120));
    expect(segments.creditsAt(s(130)), isNull);
    expect(segments.creditsAt(s(160))?.start, s(150));
    expect(segments.resumesAfterCredits(s(160), s(205)), isNull);
    // Something else follows the second roll.
    expect(segments.resumesAfterCredits(s(160), s(230)), s(200));
  });

  test('a short known scene counts, a short unknown tail does not', () {
    final only = EpisodeSegments({credits: seg(credits, 100, 200)});
    expect(only.resumesAfterCredits(s(110), s(210)), isNull);
    expect(only.resumesAfterCredits(s(110), s(215)), s(200));
    expect(
      only
          .withSegment(seg(scene, 203, 210))
          .resumesAfterCredits(s(110), s(210)),
      s(200),
    );
  });

  test('back-to-back credits are one roll', () {
    final segments = EpisodeSegments(
      {credits: seg(credits, 100, 150)},
      [seg(credits, 150, 200)],
    );
    expect(segments.resumesAfterCredits(s(110), s(200)), isNull);
    expect(segments.resumesAfterCredits(s(110), s(240)), s(200));
  });

  test('a scene past the end of this cut is ignored', () {
    final segments = EpisodeSegments({
      credits: seg(credits, 100, null),
      scene: seg(scene, 300, 330),
    });
    expect(segments.resumesAfterCredits(s(110), s(200)), isNull);
  });
}
