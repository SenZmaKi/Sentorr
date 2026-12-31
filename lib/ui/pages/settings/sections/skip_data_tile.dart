import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../skip/store.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../settings_group.dart';
import '../settings_search.dart';

/// Forgets the intros and credits found so far.
class SkipDataTile extends ConsumerWidget implements SettingsSearchable {
  const SkipDataTile({super.key});

  static const _title = 'Clear intro and credits data';

  @override
  SettingsTerms get terms => const SettingsTerms(
    _title,
    keywords: 'reset skip intros cache fingerprints',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsTile(
      icon: Icons.restart_alt_rounded,
      title: _title,
      subtitle:
          'Forgets what was found and the fingerprints used to find it. '
          'The next episode you play starts over',
      trailing: SButton(
        label: 'Clear',
        onPressed: () async {
          final ok = await confirm(
            context,
            title: 'Clear intro and credits data?',
            message:
                'Intros and credits are found again as you watch. The '
                'next episode of each season you play will not offer to '
                'skip its intro.',
            confirmLabel: 'Clear',
          );
          if (ok) await ref.read(skipStoreProvider).clear();
        },
      ),
    );
  }
}
