import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';

import '../support/fake_playback.dart' show settlePlayback;
import '../support/sound_player.dart';

const _tv = AudioDevice('wasapi/tv', 'Living room TV');
const _chosen = SoundDevice('wasapi/tv', 'Living room TV');

void main() {
  late SoundPlayer native;
  late PlaybackSound sound;
  late PlaybackPreferences saved;
  late List<String> logs;

  setUp(() {
    native = SoundPlayer();
    saved = const PlaybackPreferences();
    logs = [];
    final records = Logger.root.onRecord.listen((r) => logs.add(r.message));
    addTearDown(records.cancel);
  });

  Future<void> start(
    SoundSettings settings, {
    TargetPlatform platform = TargetPlatform.windows,
    bool spdif = true,
  }) async {
    final player = Player(platformPlayer: native);
    sound = PlaybackSound(
      player,
      settings,
      (change) => saved = change(saved),
      platform: platform,
      spdif: () => spdif,
    );
    addTearDown(() async {
      sound.dispose();
      await player.dispose();
    });
    await sound.initialize();
    native.writes.clear();
  }

  test('the latest of several quick choices wins and is remembered', () async {
    await start(const SoundSettings());
    sound.setChannels(SoundChannels.stereo).ignore();
    sound.setNightMode(true).ignore();
    sound.setChannels(SoundChannels.auto).ignore();
    await sound.setNightMode(false);
    expect(native.writes, isEmpty);
    expect(saved.sound, const SoundSettings());
    await sound.setNightMode(true);
    expect(native.properties['af'], startsWith('@night:'));
    expect(saved.sound.nightMode, isTrue);
  });

  test('passthrough and Night mode never overlap', () async {
    await start(const SoundSettings(channels: SoundChannels.passthrough));
    expect(native.properties['audio-spdif'], contains('truehd'));
    await sound.setNightMode(true);
    expect(sound.holds, {PassthroughHold.nightMode});
    expect(native.writes, ['audio-spdif=', 'af add']);
    native.writes.clear();
    await sound.setNightMode(false);
    expect(native.writes, ['af remove', 'audio-spdif=ac3,eac3,dts-hd,truehd']);
  });

  test('volume and speed pause passthrough, and closing ends it', () async {
    await start(const SoundSettings(channels: SoundChannels.passthrough));
    await native.setVolume(0);
    await settlePlayback();
    expect(native.properties['audio-spdif'], '');
    await native.setVolume(100);
    await settlePlayback();
    expect(native.properties['audio-spdif'], isNotEmpty);
    await native.setRate(1.5);
    await settlePlayback();
    expect(native.properties['audio-spdif'], '');
    await native.setRate(1);
    await settlePlayback();
    expect(native.properties['audio-spdif'], isNotEmpty);
    await sound.stopPassthrough();
    expect(native.properties['audio-spdif'], '');
    expect(saved.sound, const SoundSettings());
  });

  test('Android passes through AudioTrack and goes back', () async {
    await start(const SoundSettings(), platform: TargetPlatform.android);
    await sound.setChannels(SoundChannels.passthrough);
    expect(native.writes, ['ao=audiotrack,opensles', 'audio-spdif=ac3,dts']);
    await sound.setChannels(SoundChannels.stereo);
    expect(native.properties['ao'], 'opensles');
    expect(native.properties['audio-spdif'], '');
  });

  test('without what it needs, passthrough is Auto and says so', () async {
    await start(
      const SoundSettings(channels: SoundChannels.passthrough),
      spdif: false,
    );
    expect(sound.canPassThrough, isFalse);
    expect(sound.channels, SoundChannels.auto);
    expect(native.properties['audio-spdif'] ?? '', isEmpty);
    expect(logs.single, contains('Passthrough is not available'));
  });

  test('a missing output plays through Automatic until it returns', () async {
    native.devices(const [AudioDevice('wasapi/pc', 'Speakers')]);
    await start(const SoundSettings(device: _chosen));
    expect(sound.deviceMissing, isTrue);
    expect(native.properties['audio-device'], isNull);
    expect(logs.single, contains('Living room TV is not connected'));
    native.devices(const [AudioDevice('wasapi/pc', 'Speakers'), _tv]);
    await settlePlayback();
    expect(native.properties['audio-device'], 'wasapi/tv');
    expect(logs.last, contains('is back'));
    native.devices(const [AudioDevice('wasapi/pc', 'Speakers')]);
    await settlePlayback();
    expect(native.properties['audio-device'], 'auto');
    expect(sound.device, _chosen);
  });

  test('only one driver’s outputs are offered, and only on desktop', () async {
    native.devices(const [
      AudioDevice('pulse/a', 'Speakers'),
      AudioDevice('pulse/b', ''),
      AudioDevice('alsa/a', 'Speakers'),
    ]);
    await start(
      const SoundSettings(device: SoundDevice('pulse/a', 'Speakers')),
      platform: TargetPlatform.android,
    );
    expect(sound.devices.map((d) => d.label), ['Speakers', 'pulse/b']);
    expect(sound.canChooseDevice, isFalse);
    expect(sound.device, isNull);
  });

  test('a property mpv refuses is logged with what it kept', () async {
    native.refused.add('audio-channels');
    await start(const SoundSettings());
    logs.clear();
    await sound.setChannels(SoundChannels.stereo);
    expect(logs.single, startsWith('Could not set audio-channels to stereo'));
  });
}
