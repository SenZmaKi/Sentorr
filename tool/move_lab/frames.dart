import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/session.dart';

/// When the picture moved on in this process, by the clock both share.
///
/// mpv's `time-pos` is that of the frame its output was last given, so each
/// new value is a new frame. Whether it reached a screen is not known.
class Frames {
  Frames(this._container) {
    _container.listen(playerSessionProvider, (_, session) {
      if (session == null) {
        _wait?.cancel();
        _wait = null;
        _positions?.cancel();
        _positions = null;
      } else {
        _wait ??= Timer.periodic(
          const Duration(milliseconds: 1),
          (_) => _follow(),
        );
      }
    });
  }

  final ProviderContainer _container;
  Timer? _wait;
  StreamSubscription<Duration>? _positions;

  /// Wall time and position, both in microseconds.
  final seen = <List<int>>[];

  void _follow() {
    // Its page makes it.
    if (!_container.exists(playbackEngineProvider)) return;
    _wait?.cancel();
    _wait = null;
    _positions?.cancel();
    _positions = _container
        .read(playbackEngineProvider)
        .player
        .stream
        .position
        .listen(
          (at) => seen.add([
            DateTime.now().microsecondsSinceEpoch,
            at.inMicroseconds,
          ]),
        );
  }
}
