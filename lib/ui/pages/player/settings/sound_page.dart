import 'package:flutter/material.dart';

import '../../../../player/sound.dart';
import '../../../../settings/sound_settings.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'settings_nav.dart';

/// Night mode and the ways into channels and the output device.
class SoundRows extends StatelessWidget {
  const SoundRows({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final sound = actions.sound;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerToggleRow(
          icon: Icons.nightlight_outlined,
          label: 'Night mode',
          value: sound.nightMode,
          initial: !nav.returned,
          onChanged: sound.setNightMode,
        ),
        const PlayerMenuNote(
          'Makes quiet voices louder and loud scenes softer.',
        ),
        PlayerMenuRow(
          icon: Icons.speaker_group_outlined,
          label: 'Channels',
          value: _channelsLabel(sound.channels),
          scrollValue: true,
          chevron: true,
          initial: nav.starts(PlayerSettingsPage.channels),
          onTap: () => nav.go(PlayerSettingsPage.channels),
        ),
        if (sound.canChooseDevice)
          PlayerMenuRow(
            icon: Icons.speaker_outlined,
            label: 'Output device',
            value: sound.device?.label ?? 'Automatic',
            scrollValue: true,
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.outputDevice),
            onTap: () => nav.go(PlayerSettingsPage.outputDevice),
          ),
      ],
    );
  }
}

class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final sound = actions.sound;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerMenuHeader(title: 'Channels', onBack: nav.back),
        for (final channels in SoundChannels.values)
          if (channels != SoundChannels.passthrough || sound.canPassThrough)
            PlayerMenuRow(
              label: _channelsLabel(channels),
              scrollLabel: true,
              selected: sound.channels == channels,
              onTap: () => sound.setChannels(channels),
            ),
        PlayerMenuNote(switch (sound.channels) {
          SoundChannels.auto => 'Uses the channels your speakers have.',
          SoundChannels.stereo => 'Mixes surround sound into two channels.',
          SoundChannels.passthrough => _passthroughNote(sound.holds),
        }),
      ],
    );
  }
}

class OutputDevicePage extends StatelessWidget {
  const OutputDevicePage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final sound = actions.sound;
    final chosen = sound.device;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerMenuHeader(title: 'Output device', onBack: nav.back),
        PlayerMenuRow(
          label: 'Automatic',
          selected: chosen == null,
          onTap: () => sound.setDevice(null),
        ),
        for (final device in sound.devices)
          PlayerMenuRow(
            label: device.label,
            scrollLabel: true,
            selected: device == chosen,
            onTap: () => sound.setDevice(device),
          ),
        if (chosen != null && sound.deviceMissing) ...[
          PlayerMenuRow(
            label: chosen.label,
            scrollLabel: true,
            value: 'Not connected',
            selected: true,
            onTap: () => sound.setDevice(chosen),
          ),
          const PlayerMenuNote('Automatic plays until it is connected again.'),
        ],
      ],
    );
  }
}

String _channelsLabel(SoundChannels channels) => switch (channels) {
  SoundChannels.auto => 'Auto',
  SoundChannels.stereo => 'Stereo',
  SoundChannels.passthrough => 'Surround to receiver',
};

String _passthroughNote(Set<PassthroughHold> holds) {
  if (holds.isEmpty) {
    return 'Your receiver decodes Dolby and DTS when it can. Set the volume '
        'there: changing the volume or speed here, or turning on Night mode, '
        'has Sentorr decode the sound instead.';
  }
  final reasons = [
    if (holds.contains(PassthroughHold.nightMode)) 'turn off Night mode',
    if (holds.contains(PassthroughHold.volume)) 'set the volume to 100%',
    if (holds.contains(PassthroughHold.speed)) 'set the speed to Normal',
  ];
  final last = reasons.removeLast();
  final steps = reasons.isEmpty ? last : '${reasons.join(', ')} and $last';
  return 'Sentorr is decoding the sound for now. To send it to your receiver, '
      '$steps.';
}
