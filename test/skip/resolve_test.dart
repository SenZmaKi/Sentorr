import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/resolve.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

Segment seg(SegmentKind kind, num start, num? end, SkipSource source) =>
    Segment(kind, s(start), end == null ? null : s(end), source);

EpisodeSegments only(Segment segment) =>
    EpisodeSegments({segment.kind: segment});

void main() {
  const order = SkipSettings.defaultOrder;

  test('each segment comes from the most trusted source that found it', () {
    final found = {
      SkipSource.audio: only(
        seg(SegmentKind.intro, 145, 221, SkipSource.audio),
      ),
      SkipSource.introDb: EpisodeSegments({
        SegmentKind.intro: seg(SegmentKind.intro, 90, 150, SkipSource.introDb),
        SegmentKind.recap: seg(SegmentKind.recap, 0, 40, SkipSource.introDb),
      }),
    };
    final resolved = resolveSegments(found, order);
    expect(resolved[SegmentKind.intro]!.source, SkipSource.audio);
    expect(resolved[SegmentKind.recap]!.source, SkipSource.introDb);
    final reordered = resolveSegments(found, [
      SkipSource.introDb,
      SkipSource.audio,
    ]);
    expect(reordered[SegmentKind.intro]!.start, s(90));
  });

  test('disabled sources are ignored', () {
    final found = {
      SkipSource.introDb: only(
        seg(SegmentKind.intro, 90, 150, SkipSource.introDb),
      ),
    };
    expect(resolveSegments(found, [SkipSource.audio]).isEmpty, isTrue);
  });

  group('credits from audio and video', () {
    final audio = seg(SegmentKind.credits, 3706, 3829, SkipSource.audio);

    test('an earlier video run extends audio that starts late', () {
      // Midnight Mass: the credits music changes between episodes.
      final credits = resolveSegments({
        SkipSource.audio: only(audio),
        SkipSource.video: only(
          seg(SegmentKind.credits, 3595, null, SkipSource.video),
        ),
      }, order)[SegmentKind.credits]!;
      expect(credits.start, s(3595));
      expect(credits.end, s(3829));
    });

    test('disabled video cannot extend an audio result', () {
      final credits = resolveSegments(
        {
          SkipSource.audio: only(audio),
          SkipSource.video: only(
            seg(SegmentKind.credits, 3595, null, SkipSource.video),
          ),
        },
        [SkipSource.audio],
      )[SegmentKind.credits]!;
      expect(credits.start, audio.start);
      expect(credits.source, SkipSource.audio);
    });

    test('audio and video cannot override a more trusted chapter', () {
      final chapter = seg(SegmentKind.credits, 3800, 3900, SkipSource.chapters);
      final credits = resolveSegments({
        SkipSource.chapters: only(chapter),
        SkipSource.audio: only(audio),
        SkipSource.video: only(
          seg(SegmentKind.credits, 3595, null, SkipSource.video),
        ),
      }, order)[SegmentKind.credits]!;
      expect(credits, same(chapter));
    });

    test('video confirming the audio start keeps exact audio bounds', () {
      final credits = resolveSegments({
        SkipSource.audio: only(audio),
        SkipSource.video: only(
          seg(SegmentKind.credits, 3720, null, SkipSource.video),
        ),
      }, order)[SegmentKind.credits]!;
      expect(credits.start, s(3706));
    });

    test('video trusted over audio still takes the audio end', () {
      final credits = resolveSegments(
        {
          SkipSource.audio: only(audio),
          SkipSource.video: only(
            seg(SegmentKind.credits, 3720, null, SkipSource.video),
          ),
        },
        [SkipSource.video, SkipSource.audio],
      )[SegmentKind.credits]!;
      expect(credits.start, s(3720));
      expect(credits.end, audio.end);
    });

    test('later credits come only from the chosen source', () {
      final first = seg(SegmentKind.credits, 100, 120, SkipSource.chapters);
      final again = seg(SegmentKind.credits, 150, 200, SkipSource.chapters);
      final found = {
        SkipSource.chapters: EpisodeSegments(
          {SegmentKind.credits: first},
          [again],
        ),
        SkipSource.introDb: only(
          seg(SegmentKind.credits, 90, 200, SkipSource.introDb),
        ),
      };
      expect(resolveSegments(found, order).later, [again]);
      expect(resolveSegments(found, [SkipSource.introDb]).later, isEmpty);
    });

    test('a dark scene long before the credits is not merged', () {
      final credits = resolveSegments({
        SkipSource.audio: only(audio),
        SkipSource.video: only(
          seg(SegmentKind.credits, 3000, null, SkipSource.video),
        ),
      }, order)[SegmentKind.credits]!;
      expect(credits.start, s(3706));
    });
  });
}
