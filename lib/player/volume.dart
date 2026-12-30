import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../settings/playback_preferences.dart';

final _log = Logger('sentorr.player');

/// The player's volume, a percentage of the original level up to 200%. The
/// level from before a mute is saved with it, so unmuting restores it even
/// after a restart.
class PlaybackVolume {
  PlaybackVolume(this._player, PlaybackPreferences preferences, this._save)
    : _beforeMute = preferences.volumeBeforeMute;

  final Player _player;
  final void Function(PlaybackPreferences Function(PlaybackPreferences))? _save;
  double _beforeMute;

  Future<void> initialize(double volume) async {
    final native = _player.platform;
    if (native is NativePlayer) {
      await native.setProperty(
        'volume-max',
        PlaybackPreferences.maxVolume.toStringAsFixed(0),
      );
      final limit = await native.getProperty('volume-max');
      if (double.tryParse(limit) != PlaybackPreferences.maxVolume) {
        _log.warning('Could not set native volume limit: $limit');
      }
    }
    await _player.setVolume(volume);
  }

  Future<void> set(double volume) async {
    final next = volume.clamp(0, PlaybackPreferences.maxVolume).toDouble();
    await _player.setVolume(next);
    _save?.call((p) => p.copyWith(volume: next, volumeBeforeMute: _beforeMute));
  }

  /// Mutes, or restores the level from before; the level it goes to.
  double toggleMute() {
    final volume = _player.state.volume;
    if (volume > 0) _beforeMute = volume;
    final next = volume > 0 ? 0.0 : _beforeMute;
    set(next).ignore();
    return next;
  }
}
