// The audio segment one episode shares with the rest of its season.
import 'dart:typed_data';

import 'chromaprint.dart';
import 'matcher.dart';

/// A fingerprinted window of an episode: the opening or the ending.
class PrintWindow {
  const PrintWindow(this.points, this.start);

  final Uint32List points;

  /// Seconds into the episode where [points] begin.
  final double start;

  Duration get length =>
      Duration(milliseconds: (points.length * pointSeconds * 1000).round());
}

/// The segment [window] shares with [others], in seconds of its own episode.
/// Each pairing proposes a segment; those whose starts agree within
/// [tolerance] seconds form a cluster and the largest cluster's median wins,
/// so one odd pairing (a shared preview jingle) cannot decide.
SharedSegment? sharedWithSeason(
  PrintWindow window,
  Iterable<PrintWindow> others, {
  double minSeconds = minSegmentSeconds,
  double maxSeconds = double.infinity,
  double tolerance = 8,
}) {
  final found = [
    for (final other in others)
      ?findShared(
        window.points,
        other.points,
        minSeconds: minSeconds,
        maxSeconds: maxSeconds,
      )?.offset(window.start, other.start),
  ];
  var best = <SharedSegment>[];
  for (final seed in found) {
    final cluster = [
      for (final s in found)
        if ((s.aStart - seed.aStart).abs() <= tolerance) s,
    ];
    if (cluster.length > best.length) best = cluster;
  }
  if (best.isEmpty) return null;
  final starts = [for (final s in best) s.aStart]..sort();
  final ends = [for (final s in best) s.aEnd]..sort();
  final mid = best.length ~/ 2;
  return SharedSegment(starts[mid], ends[mid], 0, 0);
}
