import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../engine.dart';
import '../session.dart';
import '../stream/stream_status.dart';
import 'warm_landing.dart';
import 'warm_request.dart';
import 'warm_state.dart';

export 'warm_state.dart';

final _log = Logger('sentorr.player.warm');

/// An engine for [request]. Until [adopted] it must save nothing.
typedef WarmEngine = PlaybackEngine Function(
  WarmRequest request,
  bool Function() adopted,
);

/// Holds at most one engine with a film open and paused, so that playback
/// moved to this device appears at once. Nobody sees or hears it, and none of
/// what follows a player is attached, until a session takes it with [adopt].
class WarmPlayback {
  WarmPlayback({
    required this.create,
    required this.refusal,
    this.lifetime = const Duration(seconds: 60),
    this.readyTimeout = const Duration(seconds: 30),
    this.claimTimeout = const Duration(seconds: 5),
  });

  final WarmEngine create;

  /// Why nothing may be prepared now, e.g. a player is open; null when it may.
  final String? Function() refusal;

  /// How long it waits unused.
  final Duration lifetime;
  final Duration readyTimeout;

  /// How long a session that opens it has to take it.
  final Duration claimTimeout;

  final _state = ValueNotifier<WarmState?>(null);

  /// Null while nothing is prepared. A failure stays until the next attempt.
  ValueListenable<WarmState?> get state => _state;

  _Held? _held;
  Timer? _expiry;
  Future<void> _disposals = Future.value();
  int _attempt = 0, _aims = 0;
  bool _closed = false;

  /// Prepares [request] in place of anything prepared before. True once a
  /// frame is held; false when it failed or something newer replaced it. Asked
  /// again for the same, it keeps what is open, moved to the new position.
  Future<bool> warm(WarmRequest request) async {
    final attempt = ++_attempt;
    if (_closed) return false;
    if (refusal() case final reason?) {
      _log.info('Not preparing ${request.item}: $reason');
      unawaited(drop(reason));
      _fail(request, reason);
      return false;
    }
    if (_held case final held? when held.request.covers(request)) {
      _expire(held);
      return aim(request.position);
    }
    unawaited(drop('replaced'));
    _attempt = attempt;
    _state.value = WarmState(request, WarmStage.preparing);
    // One native player at a time: what it replaces goes first.
    await _disposals;
    if (attempt != _attempt) return false;
    if (refusal() case final reason?) {
      _fail(request, reason);
      return false;
    }
    final _Held held;
    try {
      held = _held = _Held(request, create);
    } on Object catch (error, stack) {
      _log.warning('Could not prepare ${request.item}', error, stack);
      _fail(request, "Couldn't open the video player.");
      return false;
    }
    _log.info('Preparing ${request.item} at ${request.position}');
    _expire(held);
    held.engine.streaming.status.addListener(_statusChanged);
    held.open();
    return _settle(held, ++_aims);
  }

  /// Moves the held frame to [position], where playback is expected to be when
  /// it moves here. True once the frame there is held.
  Future<bool> aim(Duration position) async {
    final held = _held;
    if (held == null) return false;
    final aim = ++_aims;
    held.target = position;
    final open = _state.value?.stage == WarmStage.ready;
    if (open) {
      if (near(held.engine.state.position, position)) return true;
      _state.value = WarmState(held.request, WarmStage.preparing);
      try {
        await held.engine.seek(position);
      } on Object catch (error, stack) {
        if (identical(_held, held)) {
          _log.warning('Could not move the held frame', error, stack);
          _abandon(held, "Couldn't reach the position.");
        }
        return false;
      }
    }
    return _settle(held, aim, sought: open);
  }

  /// The engine for [session], which then belongs to the caller, or null when
  /// it is not what was prepared; that is dropped. Playback starts from the
  /// session's position by itself.
  PlaybackEngine? adopt(PlayerSession? session) {
    final held = _held;
    if (held == null || session == null) return null;
    if (!held.request.opens(session)) {
      unawaited(drop('another session opened'));
      return null;
    }
    final ready = _state.value?.stage == WarmStage.ready;
    _log.info(
      'Using the prepared ${held.request.item}${ready ? '' : ', not ready yet'}',
    );
    _release();
    held.adopted = true;
    held.engine.claim(session.request);
    unawaited(land(held.engine, held.request, session));
    // A provider being built takes it, when nobody may be told of changes.
    scheduleMicrotask(() {
      if (_held == null && !_closed) _state.value = null;
    });
    return held.engine;
  }

  /// The open session changed. A player that opens for anything else needs the
  /// decoder, and one that opens for this takes it within [claimTimeout]; it
  /// cannot when the last player is still fading out and is used again.
  void sessionChanged(PlayerSession? session) {
    final held = _held;
    if (session == null) return;
    if (held == null || !held.request.opens(session)) {
      unawaited(drop('something plays here'));
      return;
    }
    _expiry?.cancel();
    _expiry = Timer(claimTimeout, () => drop('the player did not take it'));
  }

  /// Closes what is prepared, or stops preparing it, for [reason].
  Future<void> drop([String reason = 'no longer wanted']) {
    _attempt++;
    final held = _held;
    if (held != null) {
      _log.info('Dropping the prepared ${held.request.item}: $reason');
      _release();
      final before = _disposals;
      _disposals = () async {
        await before;
        try {
          await held.engine.dispose();
        } on Object catch (error, stack) {
          _log.warning('Could not close the prepared player', error, stack);
        }
      }();
    }
    if (!_closed) _state.value = null;
    return _disposals;
  }

  Future<void> close() {
    final dropped = drop('closing');
    _closed = true;
    return dropped;
  }

  /// Waits for [held] to show a frame at its target.
  Future<bool> _settle(_Held held, int aim, {bool sought = false}) async {
    bool current() => identical(_held, held) && aim == _aims;
    final clock = Stopwatch()..start();
    while (current()) {
      if (await _holdsFrame(held.engine)) {
        if (!current()) return false;
        final at = held.engine.state.position;
        if (near(at, held.target)) {
          _state.value = WarmState(held.request, WarmStage.ready, position: at);
          _log.info('Prepared ${held.request.item} at $at');
          return true;
        }
        // Aimed elsewhere before the file had opened.
        if (!sought) {
          sought = true;
          await held.engine.seek(held.target);
        } else if (clock.elapsed > const Duration(seconds: 5)) {
          // Past the end, or a file that cannot seek: hold what there is.
          held.target = at;
        }
      }
      if (current() && clock.elapsed > readyTimeout) {
        _abandon(held, 'The video took too long to open.');
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    return false;
  }

  void _statusChanged() {
    final held = _held;
    if (held == null) return;
    final status = held.engine.streaming.status.value;
    if (status?.stage case StreamStage.failed || StreamStage.reconnecting) {
      // Not while the status still tells its listeners.
      scheduleMicrotask(() {
        if (!identical(_held, held)) return;
        _abandon(held, status!.problem ?? "Couldn't open the video.");
      });
    }
  }

  void _abandon(_Held held, String problem) {
    unawaited(drop(problem));
    _fail(held.request, problem);
  }

  void _fail(WarmRequest request, String problem) {
    if (_closed) return;
    _state.value = WarmState(request, WarmStage.failed, problem: problem);
  }

  void _expire(_Held held) {
    _expiry?.cancel();
    _expiry = Timer(lifetime, () => drop('unused for ${lifetime.inSeconds}s'));
  }

  /// Lets go of the engine without closing it.
  void _release() {
    _expiry?.cancel();
    _held?.engine.streaming.status.removeListener(_statusChanged);
    _held = null;
  }
}

/// Whether playback asked for at [b] can start from [a] without a seek, which
/// costs longer than the difference.
bool near(Duration a, Duration b) =>
    (a - b).abs() <= const Duration(milliseconds: 250);

/// Whether mpv has finished opening or seeking and drew the frame there.
Future<bool> _holdsFrame(PlaybackEngine engine) async =>
    engine.streaming.status.value?.stage == StreamStage.streaming &&
    engine.state.duration > Duration.zero &&
    (engine.state.width ?? 0) > 0 &&
    await engine.holdsFrame();

class _Held {
  _Held(this.request, WarmEngine create) : target = request.position {
    engine = create(request, () => adopted);
    engine.intent.settling = true;
  }

  final WarmRequest request;
  late final PlaybackEngine engine;
  Duration target;
  bool adopted = false;

  void open() {
    // An exact seek decodes everything since the last keyframe; leaving out
    // what nobody will see halves that. Put back once playback has landed.
    final native = engine.player.platform;
    if (native is NativePlayer) {
      unawaited(native.setProperty('hr-seek-framedrop', 'yes'));
    }
    unawaited(
      engine
          .open(
            request.item,
            source: request.source,
            pinSource: true,
            start: request.position,
            requestKey: this,
          )
          .catchError((Object error, StackTrace stack) {
            _log.warning('Could not open ${request.item}', error, stack);
          }),
    );
  }
}
