// Segments from chapters a release names itself, e.g. MKV "Opening".
import '../../settings/skip_settings.dart';
import '../models.dart';

/// A chapter as mpv's `chapter-list` reports it.
typedef FileChapter = ({double time, String title});

// Checked in this order: "Mid-credits scene" and "Opening credits" are not
// the credits.
final _patterns = [
  (
    SegmentKind.postCredits,
    RegExp(
      r'\b(post|mid|after)[- ]?(the )?credits?|stinger',
      caseSensitive: false,
    ),
  ),
  (SegmentKind.recap, RegExp(r'\b(recap|previously)\b', caseSensitive: false)),
  (
    SegmentKind.intro,
    RegExp(
      r'\b(intro|opening|op|opening credits|title sequence|main titles?)\b',
      caseSensitive: false,
    ),
  ),
  (
    SegmentKind.credits,
    RegExp(
      r'\b(ending|ed|outro|credits|end credits|closing credits)\b',
      caseSensitive: false,
    ),
  ),
];

/// Each named chapter as a segment running to the next chapter, or to the
/// end of [duration]. The first intro and recap win; credits and scenes can
/// alternate, so all of theirs are kept.
EpisodeSegments segmentsFromChapters(
  List<FileChapter> chapters,
  Duration duration,
) {
  final sorted = List.of(chapters)..sort((a, b) => a.time.compareTo(b.time));
  final found = <SegmentKind, Segment>{};
  final later = <Segment>[];
  for (final (i, chapter) in sorted.indexed) {
    final kind = _patterns
        .where((p) => p.$2.hasMatch(chapter.title))
        .map((p) => p.$1)
        .firstOrNull;
    if (kind == null) continue;
    final repeats =
        kind == SegmentKind.credits || kind == SegmentKind.postCredits;
    if (found.containsKey(kind) && !repeats) continue;
    final start = Duration(milliseconds: (chapter.time * 1000).round());
    final end = i + 1 < sorted.length
        ? Duration(milliseconds: (sorted[i + 1].time * 1000).round())
        : duration;
    if (end <= start) continue;
    final segment = Segment(kind, start, end, SkipSource.chapters);
    if (found.containsKey(kind)) {
      later.add(segment);
    } else {
      found[kind] = segment;
    }
  }
  return EpisodeSegments(found, later);
}
