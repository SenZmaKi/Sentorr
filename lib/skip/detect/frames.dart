// Recognises end credits from frames of the playing video: credits are
// colourless more than dark (white or grey text, black cards).
import 'dart:math' as math;
import 'dart:typed_data';

class FrameStats {
  const FrameStats(this.dark, this.grey);

  /// From a full-size BGRA frame, such as mpv's `screenshot-raw`, reading
  /// every [step]th pixel in each direction instead of scaling it down.
  factory FrameStats.ofBgra(
    Uint8List bgra,
    int width,
    int height,
    int stride, {
    int step = 6,
  }) {
    var pixels = 0, dark = 0, grey = 0;
    for (var y = 0; y < height; y += step) {
      for (var x = 0; x < width; x += step) {
        final i = y * stride + x * 4;
        final b = bgra[i], g = bgra[i + 1], r = bgra[i + 2];
        final high = math.max(r, math.max(g, b));
        final low = math.min(r, math.min(g, b));
        pixels++;
        if ((299 * r + 587 * g + 114 * b) < 35000) dark++;
        if (high < 35 || (high - low) < 0.15 * high) grey++;
      }
    }
    return FrameStats(dark / math.max(1, pixels), grey / math.max(1, pixels));
  }

  /// Share of near-black pixels.
  final double dark;

  /// Share of near-black or nearly colourless pixels.
  final double grey;

  bool get creditLike => grey >= greyThreshold;
}

/// Tuned on live action with black cards, animated black-and-white endings
/// and movie crawls; colourful animated endings still fail it.
const greyThreshold = 0.9;

/// Credits found from sampled frames, as frames arrive during playback.
///
/// Samples come every [step] of video. The credits start at the first of a
/// run of credit-like samples that has lasted [confirm] while allowing
/// [maxGap] of other frames inside it (a logo, a fade).
class GreyRun {
  GreyRun({
    this.step = const Duration(seconds: 5),
    this.confirm = const Duration(seconds: 20),
    this.maxGap = const Duration(seconds: 6),
  });

  final Duration step, confirm, maxGap;
  Duration? _start, _last;

  /// The confirmed credits start, once the run is long enough.
  Duration? get start =>
      _start != null && _last! - _start! >= confirm ? _start : null;

  void add(Duration at, FrameStats frame) {
    if (start != null) return;
    if (_last != null && (at < _last! || at - _last! > maxGap + step)) {
      reset();
    }
    if (!frame.creditLike) {
      if (_last != null && at - _last! > maxGap + step) _start = _last = null;
      return;
    }
    _start ??= at;
    _last = at;
  }

  void reset() => _start = _last = null;
}
