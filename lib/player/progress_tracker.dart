import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:logging/logging.dart';

import 'models.dart';

/// Notes where the viewer is in the playing item: every [interval] of
/// playback, shortly after a seek, when it pauses or ends, and once more
/// when it is left.
class ProgressTracker {
  ProgressTracker(this._player, {required this.canRecord, required this.save}) {
    _subscriptions = [
      _player.stream.position.listen(_moved),
      _player.stream.playing.listen((playing) {
        if (!playing) flush();
      }),
      _player.stream.completed.listen((done) {
        if (done) flush();
      }),
    ];
  }

  /// Often enough that little is lost, rarely enough to keep writes cheap.
  static const interval = Duration(seconds: 15);

  /// A position change this large is a seek rather than playback.
  static const seekJump = Duration(seconds: 3);

  /// How long a seek must hold before it is saved, so scrubbing saves once.
  static const seekSettle = Duration(seconds: 1);

  final Player _player;

  /// Whether the player's position belongs to the item, e.g. not while
  /// another torrent or item is starting.
  final bool Function(PlaybackItem item) canRecord;
  final FutureOr<void> Function(
    PlaybackItem item,
    Duration position,
    Duration duration,
  )
  save;

  late final List<StreamSubscription<Object?>> _subscriptions;
  final _clock = Stopwatch();
  Timer? _seek;
  Duration _last = Duration.zero;
  PlaybackItem? _item;
  (Duration, Duration)? _snapshot;

  /// The snapshot last handed to [save] for [_item]. Saving it again would
  /// give stale progress a new revision, e.g. a player paused by a handoff
  /// closing after the other device synced newer progress, or re-adding an
  /// item removed from history while paused.
  (Duration, Duration)? _saved;
  Future<void> _pending = Future.value();

  /// The item now playing; the one before it is saved first.
  set item(PlaybackItem? next) {
    if (next?.id == _item?.id) return;
    flush();
    _item = next;
    _snapshot = null;
    _saved = null;
    _last = Duration.zero;
    _clock.reset();
  }

  /// Explicit seeks may save zero; player teardown resets may not.
  void seeked(Duration position) {
    final item = _item;
    if (position == Duration.zero &&
        item != null &&
        canRecord(item) &&
        _player.state.duration > Duration.zero) {
      _snapshot = (Duration.zero, _player.state.duration);
    }
  }

  void _capture() {
    final item = _item, s = _player.state;
    if (item != null &&
        canRecord(item) &&
        s.duration > Duration.zero &&
        s.position > Duration.zero) {
      _snapshot = (s.position, s.duration);
    }
  }

  void _moved(Duration position) {
    _capture();
    final jumped = (position - _last).abs() >= seekJump;
    _last = position;
    if (jumped) {
      _seek?.cancel();
      _seek = Timer(seekSettle, flush);
    }
    if (!_player.state.playing) return;
    if (!_clock.isRunning) _clock.start();
    if (_clock.elapsed >= interval) flush();
  }

  void flush() {
    _capture();
    final item = _item, snapshot = _snapshot;
    _seek?.cancel();
    _clock
      ..reset()
      ..stop();
    if (item == null || snapshot == null || snapshot == _saved) return;
    _saved = snapshot;
    final operation = Future<void>.sync(
      () => save(item, snapshot.$1, snapshot.$2),
    );
    _pending = Future.wait([_pending, operation])
        .then((_) {})
        .catchError((Object error, StackTrace stack) {
          // Let the next flush retry it.
          if (identical(_item, item) && _saved == snapshot) _saved = null;
          Logger(
            'sentorr.player.progress',
          ).warning('Could not save playback progress', error, stack);
        });
  }

  Future<void> dispose() async {
    flush();
    _item = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _pending;
  }
}
