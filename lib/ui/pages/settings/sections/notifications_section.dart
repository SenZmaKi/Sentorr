import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../notifications/notification_service.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/buttons.dart';
import '../../../components/toggle.dart';
import '../settings_group.dart';

class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key});

  /// Asks, then opens the system's settings, as it only asks once.
  Future<void> _allow(WidgetRef ref) async {
    final service = ref.read(notificationServiceProvider);
    final allowed = await service.requestPermission();
    if (!allowed) await service.openSystemSettings();
    if (ref.context.mounted) ref.invalidate(notificationsPermittedProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(settingsProvider.select((s) => s.notifications));
    final blocked = ref.watch(notificationsPermittedProvider).value == false;
    final off = n.enabled ? null : 'Notifications are off';
    Future<void> edit(
      bool on,
      NotificationSettings Function(NotificationSettings) change,
    ) async {
      // Turning one on is when the system should ask, not at a surprise.
      final settings = ref.read(settingsProvider.notifier);
      if (on) {
        await ref.read(notificationServiceProvider).requestPermission();
        if (context.mounted) ref.invalidate(notificationsPermittedProvider);
      }
      await settings.update(
        (s) => s.copyWith(notifications: change(s.notifications)),
      );
    }

    return SettingsGroup(
      title: 'Notifications',
      description: 'Shown by your system while Sentorr is running',
      children: [
        if (blocked)
          SettingsTile(
            icon: Icons.notifications_off_outlined,
            title: 'Your system isn\'t allowing notifications',
            subtitle: 'None are shown until you allow them for Sentorr',
            keywords: 'permission blocked denied',
            trailing: SButton(label: 'Allow', onPressed: () => _allow(ref)),
          ),
        SettingsTile(
          icon: Icons.notifications_outlined,
          title: 'Allow notifications',
          subtitle: 'Turn off to silence everything below',
          keywords: 'mute silence permission',
          trailing: SToggle(
            value: n.enabled,
            semanticLabel: 'Allow notifications',
            onChanged: (v) => edit(v, (n) => n.copyWith(enabled: v)),
          ),
        ),
        SettingsTile(
          icon: Icons.new_releases_outlined,
          title: 'New episodes',
          subtitle: 'When an episode airs for a series you have caught up on',
          keywords: 'series watching following airing released notifications',
          disabledBecause: off,
          trailing: SToggle(
            value: n.newEpisodes,
            semanticLabel: 'New episode notifications',
            onChanged: n.enabled
                ? (v) => edit(v, (n) => n.copyWith(newEpisodes: v))
                : null,
          ),
        ),
        SettingsTile(
          icon: Icons.download_done_rounded,
          title: 'Downloads ready',
          subtitle: 'When a download or season finishes, or a download fails',
          keywords:
              'auto download finished complete failed offline notifications '
              '',
          disabledBecause: off,
          trailing: SToggle(
            value: n.downloadsReady,
            semanticLabel: 'Download ready notifications',
            onChanged: n.enabled
                ? (v) => edit(v, (n) => n.copyWith(downloadsReady: v))
                : null,
          ),
        ),
      ],
    );
  }
}
