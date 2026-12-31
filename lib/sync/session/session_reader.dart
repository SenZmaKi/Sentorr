import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../player/cache_ranges.dart';
import '../../player/models.dart';
import '../../player/playback_controls.dart';
import '../../player/stream/stream_status.dart';
import 'shared_session.dart';

/// Which [SessionStatus] the player's own values amount to.
SessionStatus sessionStatus({
  required StreamStage? stage,
  required bool wanted,
  required bool running,
  required bool buffering,
  required bool completed,
}) {
  if (stage == StreamStage.failed) return SessionStatus.failed;
  if (stage != StreamStage.streaming) return SessionStatus.preparing;
  // Until the player has left the end, even when asked to play it again.
  if (completed) return SessionStatus.ended;
  // A seek while paused also buffers, but nothing plays when it is done.
  if (!wanted) return SessionStatus.paused;
  return running && !buffering
      ? SessionStatus.playing
      : SessionStatus.buffering;
}

/// The part of [queue] others are told about. A long-running series would
/// not fit in one message.
({List<PlaybackItem> items, int index, bool more}) queueWindow(
  PlayQueue queue,
) {
  const before = 20, most = 100;
  final all = queue.items;
  final start = (queue.index - before).clamp(0, max<int>(0, all.length - most));
  final end = min(all.length, start + most);
  return (
    items: all.length <= most ? all : all.sublist(start, end),
    index: queue.index - start,
    more: end < all.length || queue.canExtend,
  );
}

/// Reads [PlaybackControls] as a [SharedSession], keeping what they forget:
/// where the anchor is, and where playback was while its file is reopened.
class SessionReader {
  SessionReader(this._controls, this._now) {
    final item = _controls.session.value?.current;
    _item = _currentItem();
    _leaving =
        item != null &&
        _controls.local != null &&
        _controls.local!.engine.streaming.item?.id != item.id;
  }

  final PlaybackControls _controls;
  final Duration Function() _now;

  /// How far playback may be from what others work out before they are told.
  /// Standing still, any difference is a seek.
  static const _drift = Duration(seconds: 1);
  static const _stillDrift = Duration(milliseconds: 250);

  (Object, String)? _item;

  /// The queue has moved on, and the player still has the item before.
  bool _leaving = false;
  PositionAnchor? _anchor;
  Duration? _held;
  Duration _heldDuration = Duration.zero;
  ({Duration position, Duration since})? _target;
  bool _wasLoaded = false;
  PlayQueue? _queue;
  late ({List<PlaybackItem> items, int index, bool more}) _window;
  List<TimelineSpan> _buffered = const [];

  (Object, String)? _currentItem() => switch (_controls.session.value) {
    final session? when session.current != null => (
      session.request,
      session.current!.id,
    ),
    _ => null,
  };

  /// Call as the session changes, not later: the player may have opened the
  /// new item by then.
  void sessionChanged() {
    final item = _currentItem();
    if (item == _item) return;
    _item = item;
    _leaving = _controls.local != null;
    _anchor = _held = _target = null;
    _heldDuration = Duration.zero;
  }

  /// Call as the status changes: every open starts with another stage.
  void statusChanged() {
    if (_controls.status.value?.stage != StreamStage.streaming) {
      _leaving = false;
    }
  }

  StreamStage? get _stage =>
      _leaving ? StreamStage.preparing : _controls.status.value?.stage;

  /// The player has none of the file yet, or stopped to open another.
  bool get _loaded =>
      _stage == StreamStage.streaming &&
      (_controls.duration.value > Duration.zero ||
          _controls.position.value > Duration.zero);

  /// Shows [position] until the player gets there, which can take a while.
  void seeking(Duration position) {
    if (_stage != StreamStage.streaming) return;
    _target = (position: position, since: _now());
  }

  void seekFailed() => _target = null;

  bool get _arrived {
    final target = _target!;
    if ((_controls.position.value - target.position).abs() <= _drift) {
      return true;
    }
    // Overtaken by another seek, or ignored.
    return !_controls.buffering.value &&
        _now() - target.since > const Duration(seconds: 5);
  }

  /// Whether the new position is news to the others. Cheap, since it runs
  /// for every frame.
  bool moved() {
    final anchor = _anchor, loaded = _loaded;
    if (anchor == null) return false;
    if (loaded != _wasLoaded) return true;
    if (!loaded) return false;
    if (_target != null) return _arrived;
    _hold();
    return _adrift(anchor, _held!);
  }

  void _hold() {
    _heldDuration = _controls.duration.value;
    _held = _bounded(_controls.position.value);
  }

  Duration _bounded(Duration position) => position < Duration.zero
      ? Duration.zero
      : _heldDuration > Duration.zero && position > _heldDuration
      ? _heldDuration
      : position;

  bool _adrift(PositionAnchor anchor, Duration position) =>
      (position - anchor.positionAt(_now())).abs() >
      (anchor.rate == 0 ? _stillDrift : _drift);

  /// Whether more is buffered than others were told, as finely as they are.
  bool bufferedChanged() => !listEquals(_spans(), _buffered);

  List<TimelineSpan> _spans() => [
    for (final span in _controls.buffered.value)
      (start: _thousandth(span.start), end: _thousandth(span.end)),
  ];

  /// Null until it is known what plays, e.g. a series' first episode.
  SharedSession? read({required String id, required int epoch}) {
    sessionChanged();
    final session = _controls.session.value, queue = session?.queue;
    if (session == null || queue == null) return null;
    if (_target != null && _arrived) _target = null;

    final stage = _stage, loaded = _wasLoaded = _loaded;
    if (loaded) _hold();
    final wanted = _leaving
        ? _controls.local!.engine.intent.wanted
        : _controls.playing.value;
    final status = sessionStatus(
      stage: stage,
      wanted: wanted,
      running: _controls.running.value,
      buffering: _controls.buffering.value || _target != null || !loaded,
      completed: _controls.completed.value,
    );
    if (!identical(queue, _queue)) {
      _queue = queue;
      _window = queueWindow(queue);
    }
    return SharedSession(
      id: id,
      epoch: epoch,
      items: _window.items,
      index: _window.index,
      kind: queue.kind,
      more: _window.more || session.resolving,
      status: status,
      wanted: wanted,
      // One that was overcome stays in the status.
      problem: status == SessionStatus.failed
          ? _controls.status.value?.problem
          : null,
      anchor: _anchorAt(
        _target?.position ??
            _held ??
            session.starts[queue.current.id] ??
            (_leaving
                ? null
                : _controls.local?.engine.streaming.resumePosition) ??
            Duration.zero,
        status == SessionStatus.playing ? _controls.speed.value : 0,
      ),
      duration: _heldDuration,
      buffered: _buffered = _leaving ? const [] : _spans(),
      speed: _controls.speed.value,
      volume: _controls.volume.value,
      tracks: _controls.tracks.value,
      captions: _controls.captions.value,
      delays: _controls.delays.value,
    );
  }

  PositionAnchor _anchorAt(Duration position, double rate) {
    position = _bounded(position);
    final last = _anchor;
    if (last != null && last.rate == rate && !_adrift(last, position)) {
      return last;
    }
    return _anchor = PositionAnchor(position: position, rate: rate, at: _now());
  }
}

double _thousandth(double value) => (value * 1000).round() / 1000;
