import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../components/toggle.dart';
import '../settings_group.dart';

/// What Sentorr shows on the viewer's Discord profile.
class DiscordGroup extends ConsumerWidget {
  const DiscordGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsGroup(
    title: 'Discord',
    children: [
      SettingsTile(
        icon: Icons.podcasts_rounded,
        title: 'Discord status',
        subtitle: 'Show what you are watching on your Discord profile',
        keywords: 'rich presence activity privacy share profile',
        trailing: SToggle(
          value: ref.watch(
            settingsProvider.select((s) => s.window.discordPresence),
          ),
          semanticLabel: 'Discord status',
          onChanged: (v) => ref
              .read(settingsProvider.notifier)
              .update(
                (s) =>
                    s.copyWith(window: s.window.copyWith(discordPresence: v)),
              ),
        ),
      ),
    ],
  );
}
