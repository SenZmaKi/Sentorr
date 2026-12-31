import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../library/budget.dart';
import '../../../../settings/notifier.dart';
import '../../../components/space_meter.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import '../settings_search.dart';

/// How much of the drive downloads may fill.
class DownloadSpaceGroup extends StatelessWidget {
  const DownloadSpaceGroup({super.key});

  @override
  Widget build(BuildContext context) =>
      const SettingsGroup(title: 'Downloads', children: [_BudgetTile()]);
}

/// The space every download and copy may take, and what fills it: the
/// viewer's own, which stay, and automatic ones, which make room.
class _BudgetTile extends ConsumerWidget implements SettingsSearchable {
  const _BudgetTile();

  static const _title = 'Space for downloads';

  @override
  SettingsTerms get terms => const SettingsTerms(
    _title,
    keywords:
        'budget limit maximum disk storage quota size full free usage drive',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(
      settingsProvider.select((s) => s.downloads.budgetBytes),
    );
    final settings = ref.read(settingsProvider.notifier);
    final usage = ref.watch(budgetUsageProvider).value;
    return SettingsTile(
      icon: Icons.data_usage_rounded,
      title: _title,
      subtitle:
          'Downloads and copies together. Automatic ones make room by '
          "deleting what you've watched; Sentorr asks before yours go over",
      trailing: LimitField(
        value: (budget / gigabyte).round(),
        presets: const {25: '25 GB', 50: '50 GB', 100: '100 GB', 250: '250 GB'},
        example: 300,
        min: 1,
        unit: 'GB',
        semanticLabel: 'Space for downloads',
        allow: (n) => confirmLowerLimit(context, () async {
          final bytes = await ref
              .read(downloadBudgetProvider)
              .freedBy(n * gigabyte);
          if (bytes == 0) return null;
          return '${sizeLabel(bytes)} of automatic downloads will be deleted '
              'to fit $n GB. Your own downloads stay.';
        }),
        onChanged: (n) => settings.update(
          (s) => s.copyWith(
            downloads: s.downloads.copyWith(budgetBytes: n * gigabyte),
          ),
        ),
      ),
      below: Padding(
        padding: const EdgeInsets.only(top: Space.s8),
        child: SpaceMeter(
          budget: budget,
          segments: [
            SpaceSegment('Yours', usage?.yours ?? 0, SpaceKind.kept),
            SpaceSegment(
              'Automatic',
              usage?.automatic ?? 0,
              SpaceKind.reclaimable,
            ),
          ],
        ),
      ),
    );
  }
}
