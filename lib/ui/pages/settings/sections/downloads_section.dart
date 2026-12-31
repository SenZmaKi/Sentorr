import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../downloads/models.dart';
import '../../../../library/notifier.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../../../components/toggle.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/open_folder.dart';
import '../../../shared/theme/theme.dart';
import '../folder_accepted.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'auto_download_group.dart';
import 'download_budget_tile.dart';
import 'smart_download_group.dart';

typedef _Edit = void Function(
  DownloadPreferences Function(DownloadPreferences) change,
);

class DownloadsSection extends ConsumerWidget {
  const DownloadsSection({super.key});

  static const _ratios = [0.5, 1.0, 2.0, 3.0, 5.0];
  static const _minutes = [15, 30, 60, 180, 720, 1440];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(settingsProvider.select((s) => s.downloads));
    final notifier = ref.read(settingsProvider.notifier);
    void edit(DownloadPreferences Function(DownloadPreferences) change) =>
        notifier.update((a) => a.copyWith(downloads: change(a.downloads)));
    final untimed = switch (d.seeding) {
      SeedingMode.limited => null,
      SeedingMode.disabled => 'Sharing after downloading is off',
      SeedingMode.indefinitely => 'Finished downloads are always shared',
    };
    return Column(
      children: [
        SettingsGroup(
          title: 'Downloads',
          description: 'Movies and episodes saved to watch offline',
          keywords: 'offline save',
          children: [
            _FolderTile(custom: d.directory != null, edit: edit),
            const DownloadBudgetTile(),
            SettingsTile(
              icon: Icons.download_rounded,
              title: 'Simultaneous downloads',
              subtitle: 'The rest wait in order on the Downloads page',
              keywords: 'queue parallel active concurrent',
              trailing: NumberField(
                value: d.maxActive,
                min: 1,
                max: DownloadPreferences.maxSlots,
                unit: 'at once',
                semanticLabel: 'Simultaneous downloads',
                onSubmitted: (n) => edit((d) => d.copyWith(maxActive: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.pause_circle_outline_rounded,
              title: 'Pause downloads while watching',
              subtitle:
                  'Leaves the bandwidth to playback; what you watch keeps '
                  'downloading',
              keywords: 'bandwidth streaming playback priority',
              trailing: SToggle(
                value: d.pauseWhileStreaming,
                semanticLabel: 'Pause downloads while watching',
                onChanged: (v) =>
                    edit((d) => d.copyWith(pauseWhileStreaming: v)),
              ),
            ),
            // A TV has no mobile data.
            if ((Platform.isAndroid || Platform.isIOS) &&
                context.input != InputMode.remote)
              SettingsTile(
                icon: Icons.signal_cellular_alt_rounded,
                title: 'Automatic downloads on mobile data',
                subtitle: d.automaticOnMobileData
                    ? 'New episodes and smart downloads use mobile data too'
                    : 'New episodes and smart downloads wait for Wi-Fi',
                keywords: 'cellular metered data wifi network',
                trailing: SToggle(
                  value: d.automaticOnMobileData,
                  semanticLabel: 'Automatic downloads on mobile data',
                  onChanged: (v) =>
                      edit((d) => d.copyWith(automaticOnMobileData: v)),
                ),
              ),
          ],
        ),
        const AutoDownloadGroup(),
        const SmartDownloadGroup(),
        SettingsGroup(
          title: 'Sharing',
          description: 'Seeding finished downloads back to others',
          children: [
            SettingsTile(
              icon: Icons.upload_rounded,
              title: 'Share after downloading',
              subtitle: switch (d.seeding) {
                SeedingMode.disabled => 'Each download stops when it finishes',
                SeedingMode.limited =>
                  'Until both the amount and the time below are reached',
                SeedingMode.indefinitely => 'Until you delete the download',
              },
              keywords: 'seed seeding ratio upload',
              trailing: ChoiceField<SeedingMode>(
                value: d.seeding,
                options: SeedingMode.values,
                labelOf: (m) => switch (m) {
                  SeedingMode.disabled => 'Off',
                  SeedingMode.limited => 'For a while',
                  SeedingMode.indefinitely => 'Always',
                },
                semanticLabel: 'Share after downloading',
                onChanged: (m) => edit((d) => d.copyWith(seeding: m)),
              ),
            ),
            SettingsTile(
              icon: Icons.balance_rounded,
              title: 'Share at least',
              subtitle: 'Uploaded, as a multiple of the download',
              keywords: 'ratio seed',
              disabledBecause: untimed,
              trailing: ChoiceField<double>(
                value: _ratios.contains(d.seedRatio) ? d.seedRatio : 1,
                options: _ratios,
                labelOf: (r) => '${r == r.roundToDouble() ? r.round() : r}×',
                semanticLabel: 'Share at least',
                onChanged: (r) => edit((d) => d.copyWith(seedRatio: r)),
              ),
            ),
            SettingsTile(
              icon: Icons.timer_outlined,
              title: 'Share for at least',
              keywords: 'seed time minutes hours',
              disabledBecause: untimed,
              trailing: ChoiceField<int>(
                value: _minutes.contains(d.seedMinutes) ? d.seedMinutes : 30,
                options: _minutes,
                labelOf: (m) => m < 60
                    ? '$m minutes'
                    : m == 60
                    ? '1 hour'
                    : '${m ~/ 60} hours',
                semanticLabel: 'Share for at least',
                onChanged: (m) => edit((d) => d.copyWith(seedMinutes: m)),
              ),
            ),
            SettingsTile(
              icon: Icons.cloud_upload_outlined,
              title: 'Simultaneous shares',
              keywords: 'seeds active',
              disabledBecause: d.seeding == SeedingMode.disabled
                  ? 'Sharing after downloading is off'
                  : null,
              trailing: NumberField(
                value: d.maxSeeds,
                min: 1,
                max: DownloadPreferences.maxSlots,
                unit: 'at once',
                semanticLabel: 'Simultaneous shares',
                onSubmitted: (n) => edit((d) => d.copyWith(maxSeeds: n)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FolderTile extends ConsumerWidget {
  const _FolderTile({required this.custom, required this.edit});

  final bool custom;
  final _Edit edit;

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final path = await chooseFolder('Choose where downloads are saved');
    if (path == null || !context.mounted) return;
    if (p.equals(path, ref.read(downloadsDirectoryProvider))) return;
    if (!await folderAccepted(path) || !context.mounted) return;
    if (await _agreed(context, ref)) {
      edit((d) => d.copyWith(directory: path));
    }
  }

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    if (await _agreed(context, ref)) {
      edit((d) => d.copyWith(resetDirectory: true));
    }
  }

  /// Says what a new folder means for the downloads there are, if any.
  Future<bool> _agreed(BuildContext context, WidgetRef ref) async {
    final count = ref.read(libraryProvider).length;
    if (count == 0) return true;
    final one = count == 1;
    return confirm(
      context,
      title: 'Change download folder?',
      message:
          'New downloads go to the new folder. Your '
          '${one ? 'existing download stays' : '$count existing downloads stay'} '
          'in the old one and still ${one ? 'plays' : 'play'} from there. '
          'Episodes from a torrent that is still downloading or sharing also '
          'go to the old one.',
      confirmLabel: 'Change folder',
      destructive: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(downloadsDirectoryProvider);
    final elsewhere = ref
        .watch(libraryProvider)
        .where((e) => !p.isWithin(path, e.path))
        .length;
    return SettingsTile(
      icon: Icons.folder_outlined,
      title: 'Download folder',
      subtitle: [
        custom ? 'Your folder' : 'A Sentorr folder in your downloads',
        if (elsewhere > 0)
          '$elsewhere earlier ${elsewhere == 1 ? 'download is' : 'downloads are'} '
              'in another folder and still ${elsewhere == 1 ? 'plays' : 'play'}',
      ].join('; '),
      keywords: 'location directory path save',
      trailing: Wrap(
        spacing: Space.s8,
        runSpacing: Space.s8,
        children: [
          // A TV has nothing to show folders with.
          if (context.input != InputMode.remote)
            SButton(label: 'Open', onPressed: () => openFolder(path)),
          SButton(label: 'Change', onPressed: () => _choose(context, ref)),
          if (custom)
            SButton.ghost(
              label: 'Reset',
              onPressed: () => _reset(context, ref),
            ),
        ],
      ),
      below: Text(
        path,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.type.technical.copyWith(
          color: context.colors.foregroundMuted,
        ),
      ),
    );
  }
}
