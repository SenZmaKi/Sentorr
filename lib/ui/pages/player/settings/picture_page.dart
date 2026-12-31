import 'package:flutter/material.dart';

import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'settings_nav.dart';

/// How the picture is shown and decoded.
class PicturePage extends StatelessWidget {
  const PicturePage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlayerMenuHeader(title: 'Picture', onBack: nav.back),
      PlayerMenuRow(
        icon: Icons.memory_outlined,
        label: 'Video compatibility',
        chevron: true,
        initial: nav.starts(PlayerSettingsPage.compatibility, first: true),
        onTap: () => nav.go(PlayerSettingsPage.compatibility),
      ),
    ],
  );
}
