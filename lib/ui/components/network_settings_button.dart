import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pages/settings/settings_category.dart';
import '../pages/settings/settings_page.dart';
import 'app_shell.dart';
import 'buttons.dart';

/// Opens the VPN and proxy settings, from where they hold torrents back.
class NetworkSettingsButton extends ConsumerWidget {
  const NetworkSettingsButton({super.key, this.onOpen});

  /// Runs first, e.g. to close what covers the app.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SButton(
    label: 'Network settings',
    icon: Icons.vpn_lock_outlined,
    onPressed: () {
      ref.read(settingsRequestProvider.notifier).open(SettingsCategory.network);
      ref.read(appDestinationProvider.notifier).go(AppDestination.settings);
      onOpen?.call();
    },
  );
}
