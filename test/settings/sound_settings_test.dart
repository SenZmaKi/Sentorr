import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';

void main() {
  test('sound choices survive a restart', () {
    const sound = SoundSettings(
      nightMode: true,
      channels: SoundChannels.passthrough,
      device: SoundDevice('wasapi/tv', 'TV'),
    );
    final restored = PlaybackPreferences.fromJson(
      const PlaybackPreferences(sound: sound).toJson(),
    ).sound;
    expect(restored, sound);
    expect(restored.device!.label, 'TV');
    expect(restored.withDevice(null).device, isNull);
  });

  test('older and malformed files fall back', () {
    expect(
      PlaybackPreferences.fromJson({'volume': 40}).sound,
      const SoundSettings(),
    );
    for (final json in [
      null,
      3,
      <String, dynamic>{'nightMode': 'yes', 'channels': 7, 'device': 'tv'},
      <String, dynamic>{'channels': 'quad', 'device': <String, dynamic>{}},
      <String, dynamic>{
        'device': <String, dynamic>{'name': '', 'label': 'TV'},
      },
      <String, dynamic>{
        'device': <String, dynamic>{'name': 'a', 'label': 2},
      },
    ]) {
      expect(SoundSettings.fromJson(json), const SoundSettings());
    }
  });
}
