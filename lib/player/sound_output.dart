import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

final _log = Logger('sentorr.player.sound');

typedef SoundState = ({
  bool nightMode,
  bool stereo,
  bool passthrough,

  /// mpv's name for the output; null for Automatic.
  String? device,
});

/// Writes [SoundState] to mpv, one property at a time and only what changed.
class SoundOutput {
  SoundOutput(this._player, this._platform);

  final Player _player;
  final TargetPlatform _platform;
  bool _prepared = false;
  String? _defaultAo;
  final _written = <String, String>{
    'audio-spdif': '',
    'audio-channels': 'auto-safe',
    'audio-device': 'auto',
  };
  bool _night = false;

  static const _nightLabel = '@night';

  /// A compressor and a fixed lift, then a limiter for what the lift would
  /// clip. Unlike dynaudnorm and loudnorm these hold back no more than a few
  /// milliseconds, so toggling needs no seek and does not disturb the picture;
  /// they cost little, keep the sample rate (loudnorm works at 192 kHz), and
  /// a slow release keeps the background from swelling between lines.
  static const nightFilter =
      '$_nightLabel:lavfi=[acompressor=threshold=-30dB:ratio=4:attack=10'
      ':release=400:knee=6:makeup=10dB:link=maximum'
      ',alimiter=limit=-1dB:level=0]';

  /// The formats [platform]'s output can pass through, or null for none.
  /// Where the connected device refuses one, mpv decodes it instead.
  ///
  /// Windows has WASAPI, Linux PulseAudio and ALSA, and macOS CoreAudio,
  /// which switches to exclusive access for it. Android has AudioTrack; mpv
  /// limits that to the system's sample rate, a quarter of what the others
  /// need, so they would always be decoded, DTS-HD without even its core.
  static String? passthroughCodecs(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => 'ac3,eac3,dts-hd,truehd',
        TargetPlatform.android => 'ac3,dts',
        _ => null,
      };

  NativePlayer? get _native => switch (_player.platform) {
    final NativePlayer native => native,
    _ => null,
  };

  /// Waits for mpv, which by then has listed its outputs.
  Future<void> ready() async {
    final native = _native;
    if (native == null || _prepared) return;
    // Decoders that mix down themselves only return to surround with the next
    // file. mpv's own mix follows the setting at once.
    await _set(native, 'ad-lavc-downmix', 'no');
    if (_platform == TargetPlatform.android) {
      _defaultAo = await native.getProperty('ao');
    }
    _prepared = true;
  }

  Future<void> apply(SoundState next) async {
    final native = _native;
    if (native == null) return;
    // A filter cannot take a passed-through track, so the two never overlap.
    if (!next.passthrough) await _passThrough(native, false);
    await _setNight(native, next.nightMode);
    await _change(
      native,
      'audio-channels',
      next.stereo ? 'stereo' : 'auto-safe',
    );
    if (await _change(native, 'audio-device', next.device ?? 'auto')) {
      await _reviveTrack(native);
    }
    if (next.passthrough) await _passThrough(native, true);
  }

  Future<void> _passThrough(NativePlayer native, bool on) async {
    final codecs = on ? passthroughCodecs(_platform) ?? '' : '';
    if (_written['audio-spdif'] == codecs) return;
    // media_kit picks OpenSL ES on Android, which only plays decoded sound.
    final ao = _defaultAo;
    if (ao != null && ao.contains('opensles')) {
      await _set(native, 'ao', on ? 'audiotrack,opensles' : ao);
    }
    await _change(native, 'audio-spdif', codecs);
  }

  Future<void> _setNight(NativePlayer native, bool on) async {
    if (on == _night) return;
    _night = on;
    await native.command(
      on ? ['af', 'add', nightFilter] : ['af', 'remove', _nightLabel],
    );
    final filters = await native.getProperty('af');
    if (filters.contains(_nightLabel) != on) {
      _log.info('Could not turn Night mode ${on ? 'on' : 'off'}: af=$filters');
    }
  }

  /// mpv drops the audio track when its output fails to open, and does not
  /// pick it up again for another output.
  Future<void> _reviveTrack(NativePlayer native) async {
    final track = _player.state.track.audio.id;
    if (track == 'no' || _player.state.tracks.audio.length <= 2) return;
    if (await native.getProperty('aid') != 'no') return;
    _log.info('Selecting audio track $track again after its output failed');
    await native.setProperty('aid', 'no');
    await native.setProperty('aid', track);
  }

  /// Whether [value] was new.
  Future<bool> _change(NativePlayer native, String name, String value) async {
    if (_written[name] == value) return false;
    _written[name] = value;
    await _set(native, name, value);
    return true;
  }

  /// media_kit does not report a refused property, so it is read back.
  Future<void> _set(NativePlayer native, String name, String value) async {
    await native.setProperty(name, value);
    final now = await native.getProperty(name);
    if (now != value) _log.info('Could not set $name to $value: it is $now');
  }
}
