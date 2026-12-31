import 'package:flutter/material.dart';

import '../../../../player/sound.dart';
import '../../../../player/track_labels.dart';
import '../../../../settings/models.dart';
import '../../../../settings/playback_preferences.dart';
import '../../../../settings/sound_settings.dart';
import '../../../components/toggle.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// How videos sound, and the language they are heard in.
class SoundGroup extends StatelessWidget {
  const SoundGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final void Function(StreamingSettings Function(StreamingSettings)) edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final sound = s.playback.sound;
    final channels = [
      for (final c in SoundChannels.values)
        if (c != SoundChannels.passthrough || passthroughAvailable) c,
    ];
    void change(SoundSettings Function(SoundSettings) next) => edit(
      (s) => s.copyWith(
        playback: s.playback.copyWith(sound: next(s.playback.sound)),
      ),
    );
    return SettingsGroup(
      title: 'Sound',
      keywords: 'audio',
      description: 'Used for every video, and the same as in the player',
      children: [
        SettingsTile(
          icon: Icons.translate_rounded,
          title: 'Preferred audio language',
          subtitle: 'Used when playback starts. Falls back to the file default',
          keywords: 'audio tracks automatic language dub original',
          trailing: ChoiceField<String>(
            value: s.audioLanguage,
            options: {
              '',
              ...subtitleLanguages,
              if (s.audioLanguage.isNotEmpty) s.audioLanguage,
            }.toList(),
            labelOf: (language) => language.isEmpty ? 'Any language' : language,
            semanticLabel: 'Preferred audio language',
            onChanged: (language) =>
                edit((s) => s.copyWith(audioLanguage: language)),
          ),
        ),
        SettingsTile(
          icon: Icons.volume_up_outlined,
          title: 'Volume',
          subtitle: 'Above 100% makes quiet videos louder',
          keywords: 'loudness boost default audio quiet louder',
          trailing: NumberField(
            value: s.playback.volume.round(),
            max: PlaybackPreferences.maxVolume.round(),
            unit: '%',
            semanticLabel: 'Volume',
            onSubmitted: (n) => edit(
              (s) => s.copyWith(
                playback: s.playback.copyWith(volume: n.toDouble()),
              ),
            ),
          ),
        ),
        SettingsTile(
          icon: Icons.nightlight_outlined,
          title: 'Night mode',
          subtitle: 'Makes quiet voices louder and loud scenes softer',
          keywords:
              'volume levelling normalize dialogue compressor loud '
              'audio voices',
          trailing: SToggle(
            value: sound.nightMode,
            semanticLabel: 'Night mode',
            onChanged: (on) => change((p) => p.copyWith(nightMode: on)),
          ),
        ),
        SettingsTile(
          icon: Icons.speaker_group_outlined,
          title: 'Channels',
          subtitle: 'Auto uses the channels your speakers have. Stereo mixes surround sound into two',
          keywords:
              'surround stereo downmix passthrough receiver 5.1 7.1 '
              'dolby dts audio speakers headphones',
          trailing: ChoiceField<SoundChannels>(
            value: channels.contains(sound.channels)
                ? sound.channels
                : SoundChannels.auto,
            options: channels,
            width: 208,
            labelOf: (channels) => channels.label,
            semanticLabel: 'Channels',
            onChanged: (channels) =>
                change((p) => p.copyWith(channels: channels)),
          ),
        ),
      ],
    );
  }
}
