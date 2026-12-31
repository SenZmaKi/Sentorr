import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../components/toggle.dart';
import '../../../../updates/controller.dart';
import '../../../../updates/models.dart';
import '../../../../updates/schedule.dart';
import '../../../../updates/install_action.dart';
import '../../../components/buttons.dart';
import '../../../shared/title_format.dart';
import '../settings_group.dart';

/// The running version, its update, and whether updates fetch themselves.
class UpdatesSection extends ConsumerWidget {
  const UpdatesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updatesProvider);
    final controller = ref.read(updatesProvider.notifier);
    final automatic = ref.watch(
      settingsProvider.select((s) => s.updates.automaticallyDownload),
    );
    final onMobile = ref.watch(
      settingsProvider.select((s) => s.downloads.automaticOnMobileData),
    );
    final busy = {
      UpdatePhase.checking,
      UpdatePhase.downloading,
      UpdatePhase.verifying,
      UpdatePhase.preparing,
      UpdatePhase.installing,
    }.contains(state.phase);
    final status = switch (state.phase) {
      UpdatePhase.checking => 'Checking for updates…',
      UpdatePhase.available =>
        '${state.release?.displayVersion ?? 'Update'} available'
            '${automatic && ref.watch(updateDownloadHeldProvider) ? '; downloads once on Wi-Fi' : ''}',
      UpdatePhase.downloading =>
        'Downloading update${state.progress == null ? '' : ' · ${(state.progress! * 100).round()}%'}',
      UpdatePhase.verifying || UpdatePhase.preparing => 'Preparing update…',
      UpdatePhase.ready =>
        '${state.release?.displayVersion ?? 'Update'} ready to install',
      UpdatePhase.installing => 'Installing update…',
      UpdatePhase.failed => state.error ?? 'Update failed',
      UpdatePhase.unsupported => 'Updates are unavailable on this platform',
      UpdatePhase.idle when state.upToDateAt != null =>
        'You have the latest version, checked ${agoLabel(state.upToDateAt!)}',
      UpdatePhase.idle =>
        automatic
            ? 'New releases download in the background'
            : 'Check for new releases when you like',
    };
    return SettingsGroup(
      title: 'Updates',
      description: 'New releases of Sentorr, verified before they install',
      children: [
        SettingsTile(
          icon: Icons.info_outline_rounded,
          title: 'Sentorr ${state.currentVersion}',
          subtitle: status,
          keywords:
              'about version changelog release notes check install restart '
              'nightly stable',
          trailing: SButton(
            label: state.phase == UpdatePhase.ready
                ? 'Install and restart'
                : state.phase == UpdatePhase.available
                ? 'Download update'
                : state.phase == UpdatePhase.failed
                ? 'Retry'
                : 'Check for updates',
            loading: busy,
            onPressed: busy
                ? null
                : () async {
                    if (state.phase == UpdatePhase.ready) {
                      await installReadyUpdate(ref);
                    } else if (state.phase == UpdatePhase.available) {
                      await controller.download();
                    } else if (state.phase == UpdatePhase.failed) {
                      await controller.retry();
                    } else {
                      await controller.check();
                    }
                  },
          ),
        ),
        if (state.phase == UpdatePhase.downloading)
          SettingsTile(
            icon: Icons.downloading_rounded,
            title: 'Download in progress',
            trailing: SButton(
              label: 'Cancel',
              onPressed: controller.cancelDownload,
            ),
          ),
        SettingsTile(
          icon: Icons.update_rounded,
          title: 'Download updates automatically',
          subtitle:
              'Get releases ready in the background; they install '
              'when you choose'
              '${Platform.isAndroid && !onMobile ? '. They wait for Wi-Fi, as other automatic downloads do' : ''}',
          keywords: 'auto background',
          trailing: SToggle(
            value: automatic,
            semanticLabel: 'Download updates automatically',
            onChanged: (value) => ref
                .read(settingsProvider.notifier)
                .update(
                  (s) => s.copyWith(
                    updates: s.updates.copyWith(automaticallyDownload: value),
                  ),
                ),
          ),
        ),
      ],
    );
  }
}
