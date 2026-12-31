import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import 'stream/torrent_playback.dart';

final _log = Logger('sentorr.player.intent');

/// Whether the viewer wants playback running, apart from whether the native
/// player is running right now. It outlives what the player cannot: loading,
/// switching torrents, reconnecting to a device and moving through the
/// queue. Every Play and Pause goes through here; media that opens later
/// starts, or waits, to match.
class PlaybackIntent extends ChangeNotifier {
  PlaybackIntent(this._player, this._streaming) {
    _streaming.canAutoplay = _start;
    _streaming.status.addListener(_statusChanged);
    _playing = _player.stream.playing.listen((_) => _changed());
  }

  final Player _player;
  final TorrentPlayback _streaming;
  late final StreamSubscription<bool> _playing;
  bool _wanted = true, _loaded = false, _held = false, _disposed = false;

  /// Holds back a start while the app cannot play for now, e.g. in the
  /// background, without changing what the viewer wants.
  bool Function() allowed = () => true;

  /// The viewer pressed Play outside the app, as on the lock screen, so it
  /// plays on out of sight whatever the settings say, until they are back.
  bool outside = false;

  /// Playback has yet to reach where it starts from, so nothing may play. Only
  /// [settled] ends it.
  bool settling = false;

  /// What the viewer last asked for. Setting it commands nothing: it is for
  /// what is about to open.
  bool get wanted => _wanted;
  set wanted(bool value) {
    if (value == _wanted) return;
    _wanted = value;
    _changed();
  }

  /// Media is open in the player and takes its commands.
  bool get _open => _streaming.status.value?.stage == StreamStage.streaming;

  /// What a play button shows: the player's own state once media is open,
  /// and before that what it will do when it opens.
  bool get playing =>
      _open && !settling || _streaming.status.value?.stage == StreamStage.failed
      ? _player.state.playing
      : _wanted;

  Future<void> play() async {
    _held = false;
    wanted = true;
    if (_open && !settling) await _player.play();
  }

  /// Also stops media still finishing its open.
  Future<void> pause() async {
    _held = false;
    wanted = false;
    if (_player.state.playing) await _player.pause();
  }

  Future<void> toggle() => playing ? pause() : play();

  /// Undoes a pause made for the viewer, e.g. by leaving the app, unless
  /// they or the sleep timer stopped playback since.
  Future<void> resume() async {
    if (_wanted && allowed() && _open && !settling) await _player.play();
  }

  /// The app can play again: starts what opened while it could not.
  Future<void> release() async {
    if (!_held || !allowed()) return;
    _held = false;
    await resume();
  }

  /// Starts what waited for its position, unless the viewer paused it since.
  Future<void> settled() async {
    settling = false;
    if (_disposed) return;
    if (_open) await _settle();
    _changed();
  }

  bool _start() {
    if (settling) return false;
    _held = _wanted && !allowed();
    return _wanted && !_held;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// The intent can change while the native open is already under way with
  /// an older answer.
  void _statusChanged() {
    final open = _open;
    if (open != _loaded) {
      _loaded = open;
      if (open) unawaited(_settle());
    }
    _changed();
  }

  Future<void> _settle() async {
    final start = _start();
    if (start == _player.state.playing || _player.state.completed) return;
    try {
      await (start ? _player.play() : _player.pause());
    } on Object catch (error) {
      _log.warning('Could not ${start ? 'start' : 'hold'} playback: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _streaming.status.removeListener(_statusChanged);
    unawaited(_playing.cancel());
    super.dispose();
  }
}
