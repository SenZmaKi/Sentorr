import 'package:flutter/material.dart';

import '../../../../player/playback_speed.dart';
import '../../../../settings/models.dart';
import '../../../components/toggle.dart';
import '../../../shared/layout/adaptive.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// How videos start, run and pause.
class PlaybackGroup extends StatelessWidget {
  const PlaybackGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final void Function(StreamingSettings Function(StreamingSettings)) edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final speed = s.playback.speed;
    return SettingsGroup(
      title: 'Playback',
      keywords: 'player',
      children: [
        SettingsTile(
          icon: Icons.replay_rounded,
          title: 'Resume rewind',
          subtitle: 'Seconds replayed when continuing media or reopening the app. Disabled resumes at the saved position',
          keywords:
              'auto resume delay continue watching seconds rewind '
              'recovery go back',
          trailing: LimitField(
            value: s.resumeRewindSeconds,
            presets: const {0: 'Disabled'},
            example: 5,
            min: 1,
            unit: 's',
            semanticLabel: 'Resume rewind',
            onChanged: (n) => edit((s) => s.copyWith(resumeRewindSeconds: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.speed_rounded,
          title: 'Playback speed',
          subtitle: 'For every video, and the same as in the player',
          keywords: 'faster slower rate default',
          trailing: ChoiceField<double>(
            value: speed,
            options: PlaybackSpeed.presets.contains(speed)
                ? PlaybackSpeed.presets
                : ([...PlaybackSpeed.presets, speed]..sort()),
            labelOf: (speed) => PlaybackSpeed.same(speed, 1)
                ? 'Normal'
                : PlaybackSpeed.label(speed),
            semanticLabel: 'Playback speed',
            onChanged: (speed) => edit(
              (s) => s.copyWith(playback: s.playback.copyWith(speed: speed)),
            ),
          ),
        ),
        // A television always does.
        if (context.input != InputMode.remote)
          SettingsTile(
            icon: Icons.pause_circle_outline_rounded,
            title: 'Pause when leaving the app',
            subtitle: 'Resumes when you return. Pop-out playback keeps playing',
            keywords:
                'focus background alt tab resume pip picture in picture '
                'popout minimize',
            trailing: SToggle(
              value: s.pauseOnFocusLoss,
              semanticLabel: 'Pause when leaving the app',
              onChanged: (v) => edit((s) => s.copyWith(pauseOnFocusLoss: v)),
            ),
          ),
      ],
    );
  }
}
