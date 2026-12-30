import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import 'stream/torrent_playback.dart';

final _log = Logger('sentorr.player.tracks');

/// Shifts a file's audio or subtitles against its picture, for releases that
/// are out of sync. Belongs to the open file: another starts without it.
class TrackDelay extends ChangeNotifier {
  TrackDelay(this._player, this._status) {
    _status.addListener(_statusChanged);
  }

  static const step = Duration(milliseconds: 100);
  static const limit = Duration(seconds: 60);

  final Player _player;
  final ValueListenable<StreamStatus?> _status;
  Duration _audio = Duration.zero, _subtitles = Duration.zero;

  /// Positive plays later.
  Duration get audio => _audio;
  Duration get subtitles => _subtitles;

  Future<void> setAudio(Duration value) {
    _audio = _bounded(value);
    notifyListeners();
    return _apply('audio-delay', _audio);
  }

  Future<void> setSubtitles(Duration value) {
    _subtitles = _bounded(value);
    notifyListeners();
    return _apply('sub-delay', _subtitles);
  }

  Duration _bounded(Duration value) => value > limit
      ? limit
      : value < -limit
      ? -limit
      : value;

  Future<void> _apply(String property, Duration value) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    try {
      await native.setProperty(property, '${value.inMilliseconds / 1000}');
    } on Object catch (error) {
      _log.info('Could not set $property to $value: $error');
    }
  }

  /// A reconnect keeps the same file; anything else opening is another.
  void _statusChanged() {
    final stage = _status.value?.stage;
    if (stage != StreamStage.finding && stage != StreamStage.connecting) return;
    if (_audio != Duration.zero) setAudio(Duration.zero).ignore();
    if (_subtitles != Duration.zero) setSubtitles(Duration.zero).ignore();
  }

  @override
  void dispose() {
    _status.removeListener(_statusChanged);
    super.dispose();
  }
}
