import '../settings/skip_settings.dart';
import 'models.dart';

/// Picks each segment from the most trusted source that found it.
///
/// Credits are the exception when audio and video both found them and
/// overlap: audio bounds are exact but start late when the credits music
/// changes between episodes, so a video run touching the audio segment
/// extends it backwards (whichever source is trusted more).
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
    result = result.withSegment(chosen);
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
  // Video confirming the audio start, or an unrelated dark scene earlier.
  if (video.start >= audio.start || audio.start - video.start > _maxLead) {
    return chosen;
  }
  return Segment(SegmentKind.credits, video.start, audio.end, video.source);
}
