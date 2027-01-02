import 'package:flutter/material.dart';

import '../../../shared/layout/adaptive.dart';
import '../../../components/interactive.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../screenshot_action.dart';

/// Things to do rather than settings to choose, after those.
class SettingsActionRows extends StatelessWidget {
  const SettingsActionRows({super.key, required this.actions});

  final PlayerActions actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      // A television has nowhere to look at one.
      if (actions.local case final local?
          when context.input != InputMode.remote)
        ScreenshotAction(actions: local),
      if (actions.local case final local?)
        PlayerMenuRow(
          icon: Icons.analytics_outlined,
          label: shortcutLabel(context, 'Stats for nerds (D)'),
          onTap: () {
            local.toggleStats();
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
