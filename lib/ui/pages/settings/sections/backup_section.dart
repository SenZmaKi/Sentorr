import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../backup/drive/drive_config.dart';
import '../../../../backup/notifier.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// Keeping watch history safe: in a file, or on Google Drive.
class BackupSection extends ConsumerStatefulWidget {
  const BackupSection({super.key});

  @override
  ConsumerState<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<BackupSection> {
  /// What the last export and import did.
  FileBackupResult? _exported, _imported;
  bool _exporting = false, _importing = false;

  Future<void> _export() async {
    setState(() => _exporting = true);
    final result = await ref.read(backupProvider.notifier).exportFile();
    if (!mounted) return;
    setState(() {
      _exporting = false;
      _exported = result;
    });
  }

  Future<void> _import() async {
    setState(() => _importing = true);
    final result = await ref.read(backupProvider.notifier).importFile();
    if (!mounted) return;
    setState(() {
      _importing = false;
      _imported = result;
    });
  }

  Future<void> _disconnect() async {
    final ok = await confirm(
      context,
      title: 'Disconnect Google Drive?',
      message:
          'Syncing stops on this device. Backups already in your Drive stay.',
      confirmLabel: 'Disconnect',
    );
    if (ok) await ref.read(backupProvider.notifier).disconnect();
  }

  Widget? _problem(String? error) => error == null
      ? null
      : Text(
          error,
          style: context.type.caption.copyWith(color: context.colors.error),
        );

  @override
  Widget build(BuildContext context) {
    final backup = ref.watch(backupProvider);
    final notifier = ref.read(backupProvider.notifier);
    final minutes = ref.watch(
      settingsProvider.select((s) => s.backup.intervalMinutes),
    );
    return SettingsGroup(
      title: 'Backup',
      description:
          'Keeps your watch history and lists, so another device '
          'picks up where you left off. Settings stay on each device, and '
          'downloaded files are not included. Restoring merges: the latest '
          'change to each wins',
      keywords: 'restore sync watch history progress lists new device',
      children: [
        // A television has no files to pick from.
        if (context.input != InputMode.remote) ...[
          SettingsTile(
            icon: Icons.file_upload_outlined,
            title: 'Export to a file',
            subtitle: _exported?.done ?? false
                ? 'Saved the backup file'
                : 'Save a backup as a JSON file',
            below: _problem(_exported?.error),
            keywords: 'save download json transfer move',
            trailing: SButton(
              label: 'Export',
              loading: _exporting,
              onPressed: _exporting ? null : _export,
            ),
          ),
          SettingsTile(
            icon: Icons.file_download_outlined,
            title: 'Import from a file',
            subtitle: _imported?.done ?? false
                ? 'Merged the backup into your history'
                : 'Merge a backup into this device',
            below: _problem(_imported?.error),
            keywords: 'restore load json transfer move',
            trailing: SButton(
              label: 'Import',
              loading: _importing,
              onPressed: _importing ? null : _import,
            ),
          ),
        ],
        // Release builds without the credentials simply leave Drive out; a
        // developer build says why it is missing.
        if (!driveConfigured && kDebugMode)
          const SettingsTile(
            icon: Icons.cloud_off_outlined,
            title: 'Google Drive',
            subtitle:
                'Not set up in this build. Run with '
                '--dart-define-from-file=dart_defines.local.json',
            keywords: 'cloud sync account sign in',
          ),
        if (driveConfigured)
          SettingsTile(
            icon: Icons.cloud_outlined,
            title: 'Google Drive',
            subtitle: backup.connected
                ? backup.lastBackup == null
                      ? 'Connected — sync merges Drive’s records with this device'
                      : 'Synced ${agoLabel(backup.lastBackup!)} — pulls and merges changes from Drive'
                : 'Connect to restore and sync history and lists through '
                      'a private Sentorr folder in your Drive',
            keywords: 'cloud sync account sign in',
            below: _problem(backup.error),
            trailing: backup.connected
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SButton(
                        label: 'Sync now',
                        loading: backup.busy,
                        onPressed: backup.busy ? null : notifier.syncNow,
                      ),
                      const SizedBox(width: Space.s8),
                      SButton.ghost(
                        label: 'Disconnect',
                        onPressed: backup.busy ? null : _disconnect,
                      ),
                    ],
                  )
                : SButton(
                    label: 'Connect',
                    loading: backup.busy,
                    onPressed: backup.busy ? null : notifier.connect,
                  ),
          ),
        if (driveConfigured)
          SettingsTile(
            icon: Icons.schedule_rounded,
            title: 'Sync every',
            subtitle:
                'Also when you leave the app and when you come back to it',
            disabledBecause: backup.connected
                ? null
                : 'Google Drive is not connected',
            keywords: 'interval frequency automatic hourly schedule',
            trailing: ChoiceField<int>(
              value: BackupSettings.intervalOptions.contains(minutes)
                  ? minutes
                  : BackupSettings.defaultIntervalMinutes,
              options: BackupSettings.intervalOptions,
              labelOf: _intervalLabel,
              semanticLabel: 'Sync every',
              onChanged: (value) => ref
                  .read(settingsProvider.notifier)
                  .update(
                    (s) => s.copyWith(
                      backup: s.backup.copyWith(intervalMinutes: value),
                    ),
                  ),
            ),
          ),
      ],
    );
  }
}

String _intervalLabel(int minutes) => minutes < 60
    ? '$minutes minutes'
    : minutes == 60
    ? '1 hour'
    : '${minutes ~/ 60} hours';
