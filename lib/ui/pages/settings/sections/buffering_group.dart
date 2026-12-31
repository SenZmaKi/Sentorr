import 'package:flutter/material.dart';

import '../../../../settings/models.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'streaming_scope.dart';

/// How much of a stream is kept ahead of, and behind, the video.
class BufferingGroup extends StatelessWidget {
  const BufferingGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final StreamingEdit edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return SettingsGroup(
      title: 'Buffering',
      description: 'How far streams stay ahead of the video',
      children: [
        SettingsTile(
          icon: Icons.fast_forward_outlined,
          title: 'Download ahead',
          subtitle: 'Approximate minutes ahead saved to disk, or the entire file while open, even when paused. Changes apply immediately',
          keywords:
              'buffer prefetch preload stutter slow minutes entire '
              'file unlimited',
          trailing: LimitField(
            value: s.limitDownloadAhead ? s.downloadAheadMinutes : 0,
            presets: const {0: 'Entire file'},
            example: 10,
            min: 1,
            unit: 'min',
            semanticLabel: 'Download ahead',
            onChanged: (n) => edit(
              (s) => s.copyWith(
                limitDownloadAhead: n != 0,
                downloadAheadMinutes: n == 0 ? s.downloadAheadMinutes : n,
              ),
            ),
          ),
        ),
        SettingsTile(
          icon: Icons.play_circle_outline,
          title: 'Playback resume buffer',
          subtitle: 'Seconds of playable video needed before starting or resuming after buffering. More can reduce repeated stalls. Applies to the active player',
          keywords: 'buffer threshold wait stutter resume seconds',
          trailing: NumberField(
            value: s.playbackResumeBufferSeconds,
            min: 1,
            max: 60,
            unit: 's',
            semanticLabel: 'Playback resume buffer in seconds',
            onSubmitted: (n) =>
                edit((s) => s.copyWith(playbackResumeBufferSeconds: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.play_circle_outline,
          title: 'Player forward buffer',
          subtitle:
              'Video held in memory ahead of playback. 128 MiB suits most '
              'devices. Applies to the active player',
          keywords: 'memory ram cache preload',
          trailing: LimitField(
            value: s.playerForwardBufferMiB,
            presets: const {64: '64 MiB', 128: '128 MiB', 256: '256 MiB'},
            example: 200,
            min: 1,
            max: StreamingSettings.maxForwardBufferMiB,
            unit: 'MiB',
            semanticLabel: 'Player forward buffer',
            onChanged: (n) =>
                edit((s) => s.copyWith(playerForwardBufferMiB: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.replay_rounded,
          title: 'Player backward buffer',
          subtitle: 'Played video kept in memory, so jumping back is instant',
          keywords: 'memory ram cache seek rewind',
          trailing: LimitField(
            value: s.playerBackwardBufferMiB,
            presets: const {
              0: 'Off',
              32: '32 MiB',
              64: '64 MiB',
              128: '128 MiB',
            },
            example: 100,
            min: 1,
            max: StreamingSettings.maxBackwardBufferMiB,
            unit: 'MiB',
            semanticLabel: 'Player backward buffer',
            onChanged: (n) =>
                edit((s) => s.copyWith(playerBackwardBufferMiB: n)),
          ),
        ),
      ],
    );
  }
}
