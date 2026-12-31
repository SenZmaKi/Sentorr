import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../downloads/models.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// Whether finished downloads are seeded, and for how long.
class SharingGroup extends ConsumerWidget {
  const SharingGroup({super.key});

  static const _ratios = [0.5, 1.0, 2.0, 3.0, 5.0];
  static const _minutes = [15, 30, 60, 180, 720, 1440];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(settingsProvider.select((s) => s.downloads));
    void edit(DownloadPreferences Function(DownloadPreferences) change) => ref
        .read(settingsProvider.notifier)
        .update((a) => a.copyWith(downloads: change(a.downloads)));
    final untimed = switch (d.seeding) {
      SeedingMode.limited => null,
      SeedingMode.disabled => 'Sharing after downloading is off',
      SeedingMode.indefinitely => 'Finished downloads are always shared',
    };
    return SettingsGroup(
      title: 'Sharing',
      keywords: 'seeding upload',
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
          keywords: 'seed seeding ratio upload stop',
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
          keywords: 'ratio seed seeding',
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
          keywords: 'seed seeding time minutes hours',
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
          keywords: 'seeds seeding active maximum',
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
    );
  }
}
