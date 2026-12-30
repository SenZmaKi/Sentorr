import '../settings/skip_settings.dart';

enum SegmentKind { intro, recap, credits, postCredits }

/// A stretch of an episode that can be skipped, and who found it.
class Segment {
  const Segment(this.kind, this.start, this.end, this.source);

  final SegmentKind kind;
  final Duration start;

  /// Null when only the start is known, e.g. credits running to the end.
  final Duration? end;
  final SkipSource source;

  bool contains(Duration position) =>
      position >= start && (end == null || position < end!);

  @override
  String toString() =>
      '${kind.name} ${start.inMilliseconds / 1000}–'
      '${end == null ? 'end' : end!.inMilliseconds / 1000} s (${source.name})';
}

/// The least that must follow the credits to count as more of the episode;
/// anything shorter is studio logos or a fade.
const minAfterCredits = Duration(seconds: 15);

/// What is known about the item playing now.
class EpisodeSegments {
  const EpisodeSegments([this.byKind = const {}, this.later = const []]);

  /// The first segment of each kind.
  final Map<SegmentKind, Segment> byKind;

  /// Further credits and scenes, when a scene interrupts the credits.
  final List<Segment> later;

  Iterable<Segment> get all => byKind.values.followedBy(later);

  Segment? operator [](SegmentKind kind) => byKind[kind];

  /// The segment covering [position], if any.
  Segment? at(Duration position) =>
      all.where((s) => s.contains(position)).firstOrNull;

  EpisodeSegments withSegment(Segment segment) =>
      EpisodeSegments({...byKind, segment.kind: segment}, later);

  bool get isEmpty => byKind.isEmpty;

  /// The credits rolling at [position]. A scene starting inside credits ends
  /// them, even when their own end is unknown or later.
  Segment? creditsAt(Duration position) => all
      .where(
        (s) =>
            s.kind == SegmentKind.credits &&
            s.contains(position) &&
            !all.any(
              (scene) =>
                  scene.kind == SegmentKind.postCredits &&
                  scene.start >= s.start &&
                  scene.start <= position,
            ),
      )
      .firstOrNull;

  /// Where the episode resumes after the credits rolling at [position]: a
  /// known scene, or whatever follows credits that end well before the file.
  /// Null outside credits, and when nothing is known to follow them.
  Duration? resumesAfterCredits(Duration position, Duration duration) {
    final credits = creditsAt(position);
    if (credits == null) return null;
    var end = credits.end;
    // Back-to-back credits, e.g. "Ending" then "Credits", are one roll.
    final following = [
      for (final s in all)
        if (s.kind == SegmentKind.credits && s.start > credits.start) s,
    ]..sort((a, b) => a.start.compareTo(b.start));
    for (final next in following) {
      if (end == null || next.start - end >= minAfterCredits) break;
      final nextEnd = next.end;
      if (nextEnd == null || nextEnd > end) end = nextEnd;
    }
    final scenes = [
      for (final s in all)
        if (s.kind == SegmentKind.postCredits &&
            s.start > position &&
            s.start < duration)
          s.start,
    ]..sort();
    if (scenes.firstOrNull case final scene?) {
      return end == null || scene < end ? scene : end;
    }
    return end != null && duration - end >= minAfterCredits ? end : null;
  }
}
