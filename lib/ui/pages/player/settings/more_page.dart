import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../../../shared/layout/adaptive.dart';
import '../../../components/interactive.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../screenshot_action.dart';
import 'settings_nav.dart';

/// Things to do rather than settings to choose.
class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.player,
    required this.actions,
    required this.nav,
  });

  final Player player;
  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      PlayerMenuHeader(title: 'More', onBack: nav.back),
      // A television has nowhere to look at one.
      if (context.input != InputMode.remote)
        ScreenshotAction(player: player, actions: actions),
      PlayerMenuRow(
        icon: Icons.analytics_outlined,
        label: shortcutLabel(context, 'Stats for nerds (D)'),
        initial: true,
        onTap: () {
          actions.ui.toggleStats();
          actions.ui.closePanel();
        },
      ),
      if (context.input == InputMode.pointer)
        PlayerMenuRow(
          icon: Icons.keyboard_outlined,
          label: 'Keyboard shortcuts (?)',
          onTap: () => actions.showShortcuts(context),
        ),
    ],
  );
}
