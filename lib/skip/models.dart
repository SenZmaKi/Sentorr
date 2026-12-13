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

/// What is known about the item playing now.
class EpisodeSegments {
  const EpisodeSegments([this.byKind = const {}]);

  final Map<SegmentKind, Segment> byKind;

  Segment? operator [](SegmentKind kind) => byKind[kind];

  /// The segment covering [position], if any.
  Segment? at(Duration position) =>
      byKind.values.where((s) => s.contains(position)).firstOrNull;

  EpisodeSegments withSegment(Segment segment) =>
      EpisodeSegments({...byKind, segment.kind: segment});

  bool get isEmpty => byKind.isEmpty;

  /// Bounded ending chapters can be followed by story or a post-credits scene.
  bool inCredits(Duration position) {
    final credits = this[SegmentKind.credits];
    final postCredits = this[SegmentKind.postCredits];
    return credits != null &&
        credits.contains(position) &&
        (postCredits == null || position < postCredits.start);
  }
}
