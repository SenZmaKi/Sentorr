import '../settings/skip_settings.dart';
import 'models.dart';

/// Picks each segment from the most trusted source that found it.
///
/// Credits are the exception when audio and video both found them and
/// overlap: audio bounds are exact but start late when the credits music
/// changes between episodes, so a video run touching the audio segment
/// extends it backwards (whichever source is trusted more). Frames never say
/// where credits end, so the shared audio's end is used when there is one.
EpisodeSegments resolveSegments(
  Map<SkipSource, EpisodeSegments> found,
  List<SkipSource> order,
) {
  var result = const EpisodeSegments();
  for (final kind in SegmentKind.values) {
    final candidates = [for (final source in order) ?found[source]?[kind]];
    if (candidates.isEmpty) continue;
    var chosen = candidates.first;
    if (kind == SegmentKind.credits) {
      chosen = _mergeCredits({
        for (final source in order)
          source: found[source] ?? const EpisodeSegments(),
      }, chosen);
    }
    result = EpisodeSegments(
      {...result.byKind, kind: chosen},
      [
        ...result.later,
        // Later rolls and scenes belong with the first one's source.
        ...?found[chosen.source]?.later.where((s) => s.kind == kind),
      ],
    );
  }
  return result;
}

/// How much earlier than the shared audio a video run may start and still be
/// the same credits (Midnight Mass: about 2 minutes).
const _maxLead = Duration(minutes: 5);

Segment _mergeCredits(Map<SkipSource, EpisodeSegments> found, Segment chosen) {
  if (chosen.source != SkipSource.audio && chosen.source != SkipSource.video) {
    return chosen;
  }
  final audio = found[SkipSource.audio]?[SegmentKind.credits];
  final video = found[SkipSource.video]?[SegmentKind.credits];
  if (audio == null || video == null) return chosen;
  // An unrelated dark scene earlier.
  if (audio.start - video.start > _maxLead) return chosen;
  // Video confirming the audio start.
  if (video.start >= audio.start) {
    final end = audio.end;
    return chosen.source == SkipSource.video && end != null && end > video.start
        ? Segment(SegmentKind.credits, video.start, end, video.source)
        : chosen;
  }
  return Segment(SegmentKind.credits, video.start, audio.end, video.source);
}
