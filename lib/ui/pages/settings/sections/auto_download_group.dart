import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../../following/auto_downloads.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// Whether followed series download new episodes on their own, and how
/// many each keeps.
class AutoDownloadGroup extends ConsumerWidget {
  const AutoDownloadGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(settingsProvider.select((s) => s.following));
    final settings = ref.read(settingsProvider.notifier);
    Future<void> edit(FollowingSettings Function(FollowingSettings) change) =>
        settings.update((a) => a.copyWith(following: change(a.following)));
    return SettingsGroup(
      title: 'Auto-download',
      description:
          'New episodes of series you are watching download as they air, ready '
          'to watch offline',
      keywords: 'automatic new episodes offline watching following',
      children: [
        SettingsTile(
          icon: Icons.download_for_offline_outlined,
          title: 'Download new episodes',
          subtitle: switch (f.autoDownload) {
            AutoDownload.off => 'Never on their own',
            AutoDownload.chosen =>
              'For series you turn it on for, here or from their list '
                  'button',
            AutoDownload.all =>
              'For every series you are watching, unless turned off for one',
          },
          keywords: 'auto download default',
          trailing: ChoiceField<AutoDownload>(
            value: f.autoDownload,
            options: AutoDownload.values,
            labelOf: (m) => switch (m) {
              AutoDownload.off => 'Off',
              AutoDownload.chosen => 'Series I choose',
              AutoDownload.all => 'Every series',
            },
            semanticLabel: 'Download new episodes',
            // Auto-downloads check again on their own as this changes.
            onChanged: (m) => edit((f) => f.copyWith(autoDownload: m)),
          ),
        ),
        SettingsTile(
          icon: Icons.layers_outlined,
          title: 'Episodes kept per series',
          subtitle: f.keepEpisodes == 0
              ? 'Every downloaded episode stays until you delete it'
              : 'Older automatic downloads are deleted',
          keywords: 'keep retention delete old episodes space',
          disabledBecause: f.autoDownload == AutoDownload.off
              ? 'New episodes don\'t download on their own'
              : null,
          trailing: LimitField(
            value: f.keepEpisodes,
            presets: const {0: 'All'},
            example: 5,
            min: 1,
            max: FollowingSettings.maxKeptEpisodes,
            unit: 'episodes',
            semanticLabel: 'Episodes kept per series',
            allow: (n) => confirmLowerLimit(context, () async {
              final count = ref.read(autoDownloadsProvider).deletedBy(n);
              if (count == 0) return null;
              return '$count watched ${count == 1 ? 'episode' : 'episodes'} '
                  'that downloaded on ${count == 1 ? 'its' : 'their'} own will '
                  'be deleted. Your own downloads stay.';
            }),
            onChanged: (n) => edit((f) => f.copyWith(keepEpisodes: n)),
          ),
        ),
      ],
    );
  }
}
