import 'dart:async';

import 'package:logging/logging.dart';

final _log = Logger('sentorr.player.peer');

/// Bounds peer recovery across probes and native opens, not just each request.
class PeerRecoveryPolicy {
  const PeerRecoveryPolicy({
    this.budget = const Duration(seconds: 20),
    this.attemptTimeout = const Duration(seconds: 4),
    this.delays = const [
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
    ],
  });
  final Duration budget, attemptTimeout;
  final List<Duration> delays;

  Future<bool> run({
    required Future<bool> Function(Duration remaining) attempt,
    required bool Function() current,
    required Future<void> Function(Duration) wait,
  }) async {
    final clock = Stopwatch()..start();
    var index = 0;
    while (current() && clock.elapsed < budget) {
      final left = budget - clock.elapsed;
      try {
        if (await attempt(left < attemptTimeout ? left : attemptTimeout)
            .timeout(left < attemptTimeout ? left : attemptTimeout)) {
          return current();
        }
      } on Object catch (error) {
        // Transport and native failures share this finite retry budget.
        _log.info('Peer recovery attempt ${index + 1} failed: $error');
      }
      if (!current()) return false;
      final delay = delays[index.clamp(0, delays.length - 1)];
      index++;
      final remaining = budget - clock.elapsed;
      if (remaining <= Duration.zero) break;
      try {
        // The wait also releases the failed attempt, which can hang behind
        // a stuck native open; it spends the same budget.
        await wait(delay < remaining ? delay : remaining).timeout(remaining);
      } on TimeoutException {
        _log.info('Peer recovery gave up: releasing the last attempt hung');
        return false;
      }
    }
    return false;
  }
}

/// Notices that the device a video comes from has gone, which its buffer hides
/// until it runs out.
class PeerLoss {
  PeerLoss({this.grace = const Duration(seconds: 8)});

  /// Longer than a link takes to come back after a hiccup.
  final Duration grace;
  final _away = Stopwatch();
  Object? _source;

  /// Whether [source] has been out of touch for [grace], once told [linked].
  bool check(Object source, {required bool linked}) {
    if (linked || !identical(source, _source)) {
      _source = source;
      _away
        ..stop()
        ..reset();
      if (linked) return false;
    }
    _away.start();
    return _away.elapsed >= grace;
  }
}

/// Detects a peer player that stays active/buffering without advancing. Paused
/// playback, seeks, completions and source changes restart the grace period.
class PeerStallWatchdog {
  PeerStallWatchdog({
    required this.sample,
    required this.recover,
    this.grace = const Duration(seconds: 10),
    Duration interval = const Duration(seconds: 1),
  }) {
    _timer = Timer.periodic(interval, (_) => check());
  }
  final ({Object source, Duration position, bool playing, bool completed})?
  Function()
  sample;
  final void Function() recover;
  final Duration grace;
  Timer? _timer;
  Object? _source;
  Duration? _position;
  final _stationary = Stopwatch();
  bool _triggered = false;

  void check() {
    final state = sample();
    if (state == null || !state.playing || state.completed) {
      reset();
      return;
    }
    if (!identical(_source, state.source) || _position != state.position) {
      _source = state.source;
      _position = state.position;
      _triggered = false;
      _stationary
        ..reset()
        ..start();
    } else if (!_triggered && _stationary.elapsed >= grace) {
      _triggered = true;
      recover();
    }
  }

  void reset() {
    _source = null;
    _position = null;
    _triggered = false;
    _stationary
      ..stop()
      ..reset();
  }

  void dispose() => _timer?.cancel();
}
