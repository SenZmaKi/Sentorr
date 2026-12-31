import 'package:flutter/foundation.dart';

import '../../sync/session/session_reader.dart';
import '../../sync/session/shared_session.dart';
import '../linked/linked_controls.dart';
import '../playback_controls.dart';
import '../stream/stream_status.dart';
import '../volume_ceiling.dart';

/// Hears of what changes in [controls], leaving out that time passes.
class PlaybackFollower {
  PlaybackFollower(this.controls, Duration Function() now, this._changed)
    : _reader = SessionReader(controls, now) {
    _listen(controls.session, () {
      _reader.sessionChanged();
      _changed();
    });
    StreamStage? stage = controls.status.value?.stage;
    _listen(controls.status, () {
      _reader.statusChanged();
      // Download figures change all the time.
      if (stage == (stage = controls.status.value?.stage)) return;
      _changed();
    });
    // Another device tells of each seek, and watching its clock here would
    // keep a timer running for as long as it plays.
    if (controls.local != null) {
      _listen(controls.position, () {
        if (_reader.moved()) _changed();
      });
    }
    for (final value in <Listenable>[
      controls.playing,
      controls.running,
      controls.buffering,
      controls.completed,
      controls.duration,
      controls.speed,
      if (linked case final linked?) ...[linked.volume, linked.device],
    ]) {
      _listen(value, _changed);
    }
  }

  final PlaybackControls controls;
  final VoidCallback _changed;
  final SessionReader _reader;

  /// How far the other device's volume goes from here.
  final ceiling = VolumeCeiling();
  final _listened = <(Listenable, VoidCallback)>[];

  /// Null for playback here.
  late final LinkedPlaybackControls? linked = switch (controls) {
    final LinkedPlaybackControls linked => linked,
    _ => null,
  };

  /// Null until it is known what plays.
  SharedSession? read() => _reader.read(id: '', epoch: 0);

  /// Shows [position] at once, and until the player gets there.
  Future<void> seek(Duration position) async {
    if (controls.local != null) _reader.seeking(position);
    _changed();
    try {
      await controls.seek(position);
    } catch (_) {
      _reader.seekFailed();
      rethrow;
    }
  }

  void _listen(Listenable value, VoidCallback listener) {
    value.addListener(listener);
    _listened.add((value, listener));
  }

  void dispose() {
    for (final (value, listener) in _listened) {
      value.removeListener(listener);
    }
  }
}
