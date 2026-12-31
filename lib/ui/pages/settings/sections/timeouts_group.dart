import 'package:flutter/material.dart';

import '../../../../settings/models.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'streaming_scope.dart';

/// How long streams wait for a torrent before giving up on it.
class TimeoutsGroup extends StatelessWidget {
  const TimeoutsGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final StreamingEdit edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return SettingsGroup(
      title: 'Timeouts',
      description: 'How long a slow torrent gets before it counts as failed',
      children: [
        SettingsTile(
          icon: Icons.hourglass_empty_rounded,
          title: 'Connection timeout',
          subtitle:
              'How long to wait for a torrent\'s file list '
              'before giving up; applies to new streams',
          keywords: 'metadata magnet peers slow wait give up',
          trailing: NumberField(
            value: s.metadataTimeoutSeconds,
            min: 5,
            max: 600,
            unit: 's',
            semanticLabel: 'Connection timeout in seconds',
            onSubmitted: (n) =>
                edit((s) => s.copyWith(metadataTimeoutSeconds: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.timer_off_outlined,
          title: 'Stall timeout',
          subtitle:
              'How long playback waits on a piece before the '
              'torrent counts as failed; applies to new streams',
          keywords: 'piece buffering stuck frozen slow wait give up',
          trailing: NumberField(
            value: s.pieceTimeoutSeconds,
            min: 5,
            max: 600,
            unit: 's',
            semanticLabel: 'Stall timeout in seconds',
            onSubmitted: (n) => edit((s) => s.copyWith(pieceTimeoutSeconds: n)),
          ),
        ),
      ],
    );
  }
}
