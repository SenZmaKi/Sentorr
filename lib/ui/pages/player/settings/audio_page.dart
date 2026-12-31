import 'package:flutter/material.dart';

import '../../../../settings/playback_preferences.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../delay_row.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'settings_nav.dart';
import 'sound_page.dart';
import 'track_state.dart';

/// The file's audio tracks, beneath the ways into volume and sound options,
/// which a long list would otherwise push out of sight.
class AudioPage extends StatelessWidget {
  const AudioPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => TrackState(
    controls: actions.controls,
    builder: (context, tracks) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder(
          valueListenable: actions.controls.volume,
          builder: (context, volume, _) => PlayerMenuRow(
            icon: volumeIcon(volume),
            label: 'Volume',
            value: '${volume.round()}%',
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.volume),
            onTap: () => nav.go(PlayerSettingsPage.volume),
          ),
        ),
        PlayerMenuRow(
          icon: Icons.tune_rounded,
          label: 'Sound options',
          chevron: true,
          initial: nav.starts(PlayerSettingsPage.audioOptions),
          onTap: () => nav.go(PlayerSettingsPage.audioOptions),
        ),
        const PlayerMenuHeading('Track'),
        for (final t in tracks.audio)
          PlayerMenuRow(
            label: t.label,
            scrollLabel: true,
            // Pressing it again tries again.
            value: tracks.failed == t.id ? 'Couldn’t switch' : null,
            selected: tracks.playing?.id == t.id,
            initial: !nav.returned && tracks.playing?.id == t.id,
            onTap: () => actions.controls.chooseAudio(t.id),
          ),
        if (tracks.audio.isEmpty)
          const PlayerMenuNote('This video has no audio tracks.'),
      ],
    ),
  );
}

/// How the sound plays, whichever track it comes from.
class AudioOptionsPage extends StatelessWidget {
  const AudioOptionsPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final delays = actions.controls.delays.value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (actions.local case final local?)
          SoundRows(actions: local, nav: nav),
        DelayRow(
          label: 'Audio delay',
          value: delays.audio,
          remembered: delays.remembered,
          onChanged: actions.controls.setAudioDelay,
        ),
      ],
    );
  }
}

class VolumePage extends StatelessWidget {
  const VolumePage({super.key, required this.actions});

  final PlayerActions actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ValueListenableBuilder(
        valueListenable: actions.controls.volume,
        builder: (context, volume, _) => Column(
          children: context.input == InputMode.remote
              ? _levels(volume)
              : [
                  Text('${volume.round()}%', style: context.type.label),
                  Material(
                    type: MaterialType.transparency,
                    child: Slider(
                      value: volume
                          .clamp(0, PlaybackPreferences.maxVolume)
                          .toDouble(),
                      max: PlaybackPreferences.maxVolume,
                      divisions: 40,
                      label: '${volume.round()}%',
                      onChanged: (value) => actions.setVolume(value),
                    ),
                  ),
                  PlayerMenuRow(
                    label: 'Reset to 100%',
                    onTap: () => actions.setVolume(100),
                  ),
                ],
        ),
      ),
    ],
  );

  /// The set's own buttons turn it down; here it is mostly turned up, for a
  /// quiet film. A slider would keep Up and Down to itself.
  List<Widget> _levels(double volume) => [
    for (final level in const [50.0, 75.0, 100.0, 125.0, 150.0, 175.0, 200.0])
      PlayerMenuRow(
        label: '${level.round()}%',
        selected: (volume - level).abs() < 0.5,
        onTap: () => actions.setVolume(level),
      ),
  ];
}
