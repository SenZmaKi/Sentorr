import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../components/navigation.dart';
import '../../../components/toggle.dart';
import '../settings_group.dart';

class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final intro = ref.watch(settingsProvider.select((s) => s.launchIntro));
    return SettingsGroup(
      title: 'Appearance',
      description: 'How Sentorr looks',
      children: [
        SettingsTile(
          icon: Icons.contrast_rounded,
          title: 'Theme',
          subtitle: 'Follow your system, or always use light or dark',
          keywords: 'colors night dark light mode black white',
          trailing: SegmentedTabs(
            value: mode,
            segments: const {
              ThemeMode.system: 'System',
              ThemeMode.light: 'Light',
              ThemeMode.dark: 'Dark',
            },
            onChanged: (m) => ref
                .read(settingsProvider.notifier)
                .update((s) => s.copyWith(themeMode: m)),
          ),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsTile(
            icon: Icons.animation_rounded,
            title: 'Opening animation',
            subtitle: 'Play the animated logo and its sound as Sentorr opens',
            keywords: 'intro launch startup splash logo sound',
            trailing: SToggle(
              value: intro,
              semanticLabel: 'Opening animation',
              onChanged: (v) => ref
                  .read(settingsProvider.notifier)
                  .update((s) => s.copyWith(launchIntro: v)),
            ),
          ),
      ],
    );
  }
}
