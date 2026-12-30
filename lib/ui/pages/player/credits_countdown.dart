import '../../../settings/skip_settings.dart';
import '../../../skip/models.dart';

const creditsCountdown = Duration(seconds: 10);

/// One item's credits countdown, measured in playback time so pausing holds it.
/// Detection can arrive after the credits started (frame detection needs 20 s),
/// or the viewer can seek into them. Both must still offer time to dismiss.
/// Credits with more of the episode after them never count down.
class CreditsCountdown {
  Duration? _at, _start, _lastPosition;
  int? _seekGeneration;

  Duration? nextItemAt(
    EpisodeSegments segments,
    SkipSettings settings,
    Duration position, {
    required Duration duration,
    int seekGeneration = 0,
    bool offered = true,
  }) {
    final start = segments.creditsAt(position)?.start;
    if (!offered ||
        !settings.autoPlayNext ||
        start == null ||
        segments.resumesAfterCredits(position, duration) != null) {
      reset();
      return null;
    }
    if (_start != start ||
        _seekGeneration != seekGeneration ||
        (_lastPosition != null && position < _lastPosition!)) {
      _at = null;
    }
    _start = start;
    _seekGeneration = seekGeneration;
    _lastPosition = position;
    return _at ??= position + creditsCountdown;
  }

  void reset() {
    _at = _start = _lastPosition = null;
    _seekGeneration = null;
  }
}
