import 'package:media_kit/media_kit.dart';

import 'fake_playback.dart';

class _Playback extends FakePlayback {
  void emitVolume(double volume) => volumeController.add(volume);
  void emitRate(double rate) => rateController.add(rate);
  void emitDevices(List<AudioDevice> devices) =>
      audioDevicesController.add(devices);
}

/// Remembers mpv's properties and filters, and the order they were set in.
class SoundPlayer implements NativePlayer {
  final _playback = _Playback();
  final properties = <String, String>{'ao': 'opensles', 'aid': '1'};
  final writes = <String>[];

  /// Properties mpv will not take.
  final refused = <String>{};

  @override
  PlayerState get state => _playback.state;
  @override
  PlayerStream get stream => _playback.stream;

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    await Future<void>.delayed(Duration.zero);
    writes.add('$property=$value');
    if (!refused.contains(property)) properties[property] = value;
  }

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async => properties[property] ?? '';

  @override
  Future<void> command(
    List<String> command, {
    bool waitForInitialization = true,
  }) async {
    writes.add(command.take(2).join(' '));
    properties['af'] = command[1] == 'add' ? command[2] : '';
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {
    _playback.state = state.copyWith(volume: volume);
    _playback.emitVolume(volume);
  }

  @override
  Future<void> setRate(double rate, {bool synchronized = true}) async {
    _playback.state = state.copyWith(rate: rate);
    _playback.emitRate(rate);
  }

  void devices(List<AudioDevice> devices) {
    _playback.state = state.copyWith(
      audioDevices: [const AudioDevice('auto', 'Autoselect'), ...devices],
    );
    _playback.emitDevices(state.audioDevices);
  }

  @override
  Future<void> dispose({bool synchronized = true}) => _playback.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
