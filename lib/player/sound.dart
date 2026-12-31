import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../settings/playback_preferences.dart';
import '../settings/sound_settings.dart';
import '../shared/ffmpeg/muxers.dart';
import 'sound_output.dart';

final _log = Logger('sentorr.player.sound');

/// What keeps the sound from reaching a receiver untouched. mpv cannot
/// filter, scale or stretch a passed-through track, so any of these has it
/// decoded here instead, where they all work.
enum PassthroughHold { nightMode, volume, speed }

/// Night mode, channels and the output device. They belong to the player
/// rather than a file, so each one opened keeps them.
class PlaybackSound extends ChangeNotifier {
  PlaybackSound(
    this._player,
    this._settings,
    this._save, {
    TargetPlatform? platform,
    this._spdif = _bundledSpdif,
  }) : _platform = platform ?? defaultTargetPlatform {
    _subscriptions = [
      _player.stream.audioDevices.listen((_) => _devicesChanged()),
      _player.stream.volume.listen((_) => _levelChanged()),
      _player.stream.rate.listen((_) => _levelChanged()),
    ];
  }

  final Player _player;
  final void Function(PlaybackPreferences Function(PlaybackPreferences))? _save;
  final TargetPlatform _platform;
  final bool Function() _spdif;
  late final List<StreamSubscription<void>> _subscriptions;
  late final _output = SoundOutput(_player, _platform);
  SoundSettings _settings;
  Future<void> _commands = Future.value();
  bool _missing = false, _closing = false, _disposed = false;

  bool get nightMode => _settings.nightMode;

  /// The viewer's choice, or Auto where this platform cannot carry it out.
  SoundChannels get channels =>
      _settings.channels == SoundChannels.passthrough && !canPassThrough
      ? SoundChannels.auto
      : _settings.channels;

  /// Whether the platform's output takes a passed-through track, and the
  /// bundled FFmpeg can wrap one for it. Without that mpv plays nothing.
  late final bool canPassThrough = _canPassThrough(_platform, _spdif);

  /// Phones and televisions choose the output themselves.
  bool get canChooseDevice => switch (_platform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };

  /// The chosen output, connected or not; null for Automatic.
  SoundDevice? get device => canChooseDevice ? _settings.device : null;

  /// The chosen output is not connected, so Automatic plays instead.
  bool get deviceMissing => device != null && !_connected(device!);

  /// The outputs of the first driver listed, which is the one mpv prefers.
  /// Others on the system list the same outputs again.
  List<SoundDevice> get devices {
    String driver(AudioDevice d) => d.name.split('/').first;
    final all = _player.state.audioDevices.where((d) => d.name != 'auto');
    if (all.isEmpty) return const [];
    final first = driver(all.first);
    return [
      for (final d in all)
        if (driver(d) == first)
          SoundDevice(d.name, d.description.isEmpty ? d.name : d.description),
    ];
  }

  Set<PassthroughHold> get holds => {
    if (nightMode) PassthroughHold.nightMode,
    if (_player.state.volume.round() != 100) PassthroughHold.volume,
    if ((_player.state.rate - 1).abs() > 0.001) PassthroughHold.speed,
  };

  bool get _passing =>
      !_closing && channels == SoundChannels.passthrough && holds.isEmpty;

  Future<void> initialize() {
    if (_settings.channels == SoundChannels.passthrough && !canPassThrough) {
      _log.info('Passthrough is not available here; decoding the sound');
    }
    return _apply();
  }

  Future<void> setNightMode(bool on) => _set(_settings.copyWith(nightMode: on));
  Future<void> setChannels(SoundChannels channels) =>
      _set(_settings.copyWith(channels: channels));
  Future<void> setDevice(SoundDevice? device) =>
      _set(_settings.withDevice(device));

  Future<void> _set(SoundSettings next) {
    final applied = follow(next);
    _save?.call((p) => p.copyWith(sound: next));
    return applied;
  }

  /// Takes up settings changed elsewhere, such as by a reset.
  Future<void> follow(SoundSettings next) {
    if (next == _settings) return _commands;
    _settings = next;
    notifyListeners();
    return _apply();
  }

  /// Decodes the sound from here on: a mute cannot reach a receiver.
  Future<void> stopPassthrough() {
    _closing = true;
    return _apply();
  }

  void _levelChanged() {
    if (channels != SoundChannels.passthrough) return;
    notifyListeners();
    unawaited(_apply());
  }

  void _devicesChanged() {
    notifyListeners();
    unawaited(_apply());
  }

  bool _connected(SoundDevice device) =>
      _player.state.audioDevices.any((d) => d.name == device.name);

  /// Each write reads the choices as they are by then, so the latest wins.
  Future<void> _apply() => _commands = _commands.then((_) async {
    if (_disposed) return;
    try {
      await _output.ready();
      if (_disposed) return;
      _noteDevice();
      await _output.apply((
        nightMode: nightMode,
        stereo: channels == SoundChannels.stereo,
        passthrough: _passing,
        device: deviceMissing ? null : device?.name,
      ));
    } on Object catch (error) {
      if (!_disposed) _log.info('Could not set up the sound: $error');
    }
  });

  void _noteDevice() {
    if (deviceMissing == _missing) return;
    _missing = deviceMissing;
    if (device case final device?) {
      _log.info(
        _missing
            ? 'Audio output ${device.label} is not connected; '
                  'playing through Automatic'
            : 'Audio output ${device.label} is back',
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}

bool _canPassThrough(TargetPlatform platform, bool Function() spdif) =>
    SoundOutput.passthroughCodecs(platform) != null && spdif();

/// [PlaybackSound.canPassThrough] on this device, without a player open.
final bool passthroughAvailable = _canPassThrough(
  defaultTargetPlatform,
  _bundledSpdif,
);

bool _bundledSpdif() {
  try {
    return ffmpegHasMuxer('spdif');
  } on ArgumentError catch (error) {
    _log.info('Could not check for passthrough: $error');
    return false;
  }
}
