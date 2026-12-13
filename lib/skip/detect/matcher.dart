// Finds the longest audio segment two fingerprints share, after aligning them.
import 'dart:typed_data';

import 'chromaprint.dart';

/// Bits two points may differ by and still count as the same sound.
const maxBitDifference = 6;

/// Gap tolerated inside a run, e.g. a sound effect over the theme.
const maxGapSeconds = 3.5;
const minSegmentSeconds = 15.0;

class SharedSegment {
  const SharedSegment(this.aStart, this.aEnd, this.bStart, this.bEnd);

  /// Seconds relative to the start of each fingerprinted window.
  final double aStart, aEnd, bStart, bEnd;

  double get duration => aEnd - aStart;

  SharedSegment offset(double a, double b) =>
      SharedSegment(aStart + a, aEnd + a, bStart + b, bEnd + b);
}

/// The longest segment of at least [minSeconds] heard in both [a] and [b].
SharedSegment? findShared(
  Uint32List a,
  Uint32List b, {
  double minSeconds = minSegmentSeconds,
  double maxSeconds = double.infinity,
}) {
  SharedSegment? best;
  for (final shift in _candidateShifts(a, b)) {
    final run = _longestRun(a, b, shift);
    if (run == null) continue;
    if (run.duration < minSeconds || run.duration > maxSeconds) continue;
    if (best == null || run.duration > best.duration) best = run;
  }
  return best;
}

/// Offsets (index in [a] minus index in [b]) where identical or near-identical
/// points occur, so only plausible alignments are scored.
Set<int> _candidateShifts(Uint32List a, Uint32List b) {
  final index = <int, int>{};
  for (var i = 0; i < a.length; i++) {
    index[a[i]] = i;
  }
  final shifts = <int>{};
  for (var j = 0; j < b.length; j++) {
    final point = b[j];
    final exact = index[point];
    if (exact != null) shifts.add(exact - j);
    for (var bit = 0; bit < 32; bit++) {
      final near = index[point ^ (1 << bit)];
      if (near != null) shifts.add(near - j);
    }
  }
  return shifts;
}

SharedSegment? _longestRun(Uint32List a, Uint32List b, int shift) {
  final maxGap = (maxGapSeconds / pointSeconds).round();
  final from = shift < 0 ? -shift : 0;
  final to = (a.length - shift).clamp(0, b.length);
  int? runStart, last;
  int? bestStart, bestEnd;
  for (var j = from; j < to; j++) {
    if (_bitCount(a[j + shift] ^ b[j]) > maxBitDifference) continue;
    if (last == null || j - last > maxGap) runStart = j;
    last = j;
    if (bestStart == null || j - runStart! > bestEnd! - bestStart) {
      bestStart = runStart;
      bestEnd = j;
    }
  }
  if (bestStart == null) return null;
  return SharedSegment(
    (bestStart + shift) * pointSeconds,
    (bestEnd! + shift) * pointSeconds,
    bestStart * pointSeconds,
    bestEnd * pointSeconds,
  );
}

int _bitCount(int v) {
  v = v - ((v >> 1) & 0x55555555);
  v = (v & 0x33333333) + ((v >> 2) & 0x33333333);
  return (((v + (v >> 4)) & 0x0F0F0F0F) * 0x01010101 & 0xFFFFFFFF) >> 24;
}
