import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/settings_reset.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../../../shared/title_format.dart';
import '../settings_group.dart';

class ResetGroup extends ConsumerWidget {
  const ResetGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsGroup(
    title: 'Reset',
    description: 'Start over with Sentorr\'s defaults',
    children: [
      SettingsTile(
        icon: Icons.restart_alt_rounded,
        title: 'Reset settings',
        subtitle:
            'All but the theme, VPN and proxy, and the space for '
            'files. Progress, lists and downloads stay',
        keywords: 'defaults factory restore start over',
        trailing: SButton.destructive(
          label: 'Reset',
          onPressed: () => confirmResetSettings(context, ref),
        ),
      ),
    ],
  );
}

/// Asks before resetting settings, saying what happens to downloads as
/// they stand now, and resets once confirmed.
Future<void> confirmResetSettings(BuildContext context, WidgetRef ref) async {
  final reset = ref.read(settingsResetProvider);
  final impact = await reset.impact();
  if (!context.mounted) return;
  final ok = await confirm(
    context,
    title: 'Reset settings?',
    message: resetMessage(impact),
    confirmLabel: 'Reset',
  );
  if (ok) await reset.reset();
}

@visibleForTesting
String resetMessage(ResetImpact impact) {
  final budget = sizeLabel(impact.usage.budget);
  return [
    'Settings return to their defaults, except the theme, the VPN interface '
        'and proxy, the $budget space for downloads and the space for '
        'watched torrents.',
    if (impact.handed > 0)
      'Smart downloads turn off. ${_handed(impact)}'
    else if (impact.smartOn)
      'Smart downloads turn off.',
    if (impact.handed > 0 && impact.overBudget)
      'Your downloads will take ${sizeLabel(impact.yours)}, more than the '
          '$budget space for downloads. Series won\'t download new episodes '
          'until there\'s room, and your next download asks for more space.'
    else if (impact.handed > 0 && impact.room < impact.usage.budget / 10)
      'That leaves ${sizeLabel(impact.room)} of the $budget for series to '
          'download new episodes into.',
  ].join('\n\n');
}

String _handed(ResetImpact impact) {
  final size = sizeLabel(impact.handedBytes);
  if (impact.handed == 1) {
    return 'The download they made ($size) becomes yours: it stays after '
        'you watch it, until you delete it.'
        '${impact.unfinished == 0 ? '' : ' It keeps downloading.'}';
  }
  final unfinished = switch (impact.unfinished) {
    0 => '',
    1 => ' The unfinished one keeps downloading.',
    final n when n == impact.handed => ' They keep downloading.',
    final n => ' The $n unfinished ones keep downloading.',
  };
  return 'The ${impact.handed} downloads they made ($size) become yours: '
      'they stay after you watch them, until you delete them.$unfinished';
}
