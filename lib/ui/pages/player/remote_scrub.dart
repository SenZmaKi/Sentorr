import 'dart:async';

import 'package:flutter/foundation.dart';

/// Moving along the timeline with Left and Right: presses add up to one
/// [target], which is seeked to once they stop, so a stream fetches a single
/// position however long a key was held.
class RemoteScrub extends ChangeNotifier {
  RemoteScrub({
    required this.position,
    required this.duration,
    required this.onSeek,
    this.seeking,
  });

  final Duration Function() position, duration;
  final ValueChanged<Duration> onSeek;

  /// Whether the player is still working on the last seek.
  final bool Function()? seeking;

  /// After the last press, before seeking there. Longer than the wait before
  /// a held key first repeats.
  static const settle = Duration(milliseconds: 800);

  /// The least time between steps of a held key, however fast it repeats.
  static const pace = Duration(milliseconds: 100);

  /// How long a seek may take to show, and again for as long as it loads.
  static const _landing = Duration(seconds: 2);

  /// Seconds a step covers, and how many steps of it a held key takes before
  /// the next.
  static const _speeds = [(10, 10), (20, 10), (30, 15), (60, 0)];

  Timer? _settling, _pacing, _landed;
  Duration? _target, _sent;
  int _held = 0;

  /// Where the viewer is about to go; null when not scrubbing.
  Duration? get target => _target;
  bool get active => _target != null;

  /// What the seek bar shows instead of the player's own position: where the
  /// viewer is scrubbing, then where they landed until playback is there.
  Duration? get shown => _target ?? _awaited;

  Duration? get _awaited {
    final sent = _sent;
    if (sent != null && (position() - sent).abs() < _landing) _arrive();
    return _sent;
  }

  /// One press back (-1) or forward (1), or a [repeat] of one held. False
  /// when there is no known length to move along.
  bool press(int direction, {bool repeat = false}) {
    final length = duration();
    if (length <= Duration.zero) {
      cancel();
      return false;
    }
    // A key still down after its scrub was cancelled starts no other.
    if (repeat && !active) return true;
    _settling?.cancel();
    _settling = Timer(settle, commit);
    if (repeat && (_pacing?.isActive ?? false)) return true;
    _held = repeat ? _held + 1 : 0;
    _pacing?.cancel();
    _pacing = Timer(pace, () {});
    final to = (_target ?? _awaited ?? position()) + _step(length) * direction;
    _target = to < Duration.zero
        ? Duration.zero
        : to > length
        ? length
        : to;
    notifyListeners();
    return true;
  }

  Duration _step(Duration length) {
    var seconds = 0, left = _held;
    for (final (size, steps) in _speeds) {
      seconds = size;
      if (left < steps) break;
      left -= steps;
    }
    // Never fewer than 60 steps from end to end, or a short video would fly
    // past.
    final most = length.inSeconds ~/ 60;
    return Duration(
      seconds: seconds > most ? (most > 10 ? most : 10) : seconds,
    );
  }

  /// Seeks to [target] now.
  void commit() {
    final to = _target;
    if (to == null) return;
    _stop();
    _sent = to;
    _await();
    notifyListeners();
    onSeek(to);
  }

  /// Leaves playback where it is.
  void cancel() {
    if (_target == null) return;
    _stop();
    notifyListeners();
  }

  /// Another video is on: nothing of the last one's applies.
  void reset() {
    _arrive();
    cancel();
  }

  void _stop() {
    _settling?.cancel();
    _pacing?.cancel();
    _target = null;
    _held = 0;
  }

  void _await() {
    _landed?.cancel();
    _landed = Timer(_landing, () {
      if (seeking?.call() ?? false) return _await();
      _arrive();
      notifyListeners();
    });
  }

  void _arrive() {
    _landed?.cancel();
    _sent = null;
  }

  @override
  void dispose() {
    _stop();
    _landed?.cancel();
    super.dispose();
  }
}
