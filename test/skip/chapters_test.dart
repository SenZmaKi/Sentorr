import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/detect/chapters.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/ui/pages/player/seek_track.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  test('named chapters become segments running to the next chapter', () {
    final segments = segmentsFromChapters([
      (time: 0, title: 'Prologue'),
      (time: 90, title: 'Opening'),
      (time: 180, title: 'Part A'),
      (time: 1290, title: 'Ending'),
      (time: 1380, title: 'Preview'),
    ], s(1420));
    expect(segments[SegmentKind.intro]!.start, s(90));
    expect(segments[SegmentKind.intro]!.end, s(180));
    expect(segments[SegmentKind.credits]!.start, s(1290));
    expect(segments[SegmentKind.credits]!.end, s(1380));
    expect(segments[SegmentKind.intro]!.source, SkipSource.chapters);
  });

  test('common names are recognised in any case', () {
    SegmentKind? kind(String title) => segmentsFromChapters([
      (time: 10, title: title),
    ], s(100)).byKind.keys.firstOrNull;
    expect(kind('OP'), SegmentKind.intro);
    expect(kind('Intro'), SegmentKind.intro);
    expect(kind('Opening Credits'), SegmentKind.intro);
    expect(kind('ED'), SegmentKind.credits);
    expect(kind('End Credits'), SegmentKind.credits);
    expect(kind('Recap'), SegmentKind.recap);
    expect(kind('Post-Credits Scene'), SegmentKind.postCredits);
    expect(kind('Mid-Credits Scene'), SegmentKind.postCredits);
    expect(kind('After Credits'), SegmentKind.postCredits);
    expect(kind('After the Credits'), SegmentKind.postCredits);
    expect(kind('Chapter 3'), isNull);
    expect(kind('Development'), isNull);
  });

  test('credits and scenes that alternate are all kept', () {
    final segments = segmentsFromChapters([
      (time: 100, title: 'Credits'),
      (time: 120, title: 'Mid-credits scene'),
      (time: 150, title: 'Credits'),
      (time: 200, title: 'Post-credits scene'),
    ], s(230));
    expect(segments[SegmentKind.credits]!.start, s(100));
    expect(segments[SegmentKind.postCredits]!.start, s(120));
    expect(segments.later.map((x) => (x.kind, x.start, x.end)), [
      (SegmentKind.credits, s(150), s(200)),
      (SegmentKind.postCredits, s(200), s(230)),
    ]);
  });

  test('the last chapter runs to the end of the file', () {
    final credits = segmentsFromChapters([
      (time: 0, title: 'Episode'),
      (time: 1300, title: 'Credits'),
    ], s(1400))[SegmentKind.credits]!;
    expect(credits.end, s(1400));
  });

  test('the seek bar names the chapter under the pointer', () {
    const chapters = <SeekChapter>[(start: 0.1, end: 0.2, label: 'Intro')];
    expect(chapterAt(chapters, 0.15)?.label, 'Intro');
    expect(chapterAt(chapters, 0.2), isNull);
  });
}
