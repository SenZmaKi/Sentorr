import 'package:flutter/material.dart';

import '../../../../settings/picture_settings.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import 'picture_page.dart';
import 'settings_nav.dart';

/// When to smooth interlaced video.
class DeinterlacingPage extends StatelessWidget {
  const DeinterlacingPage({
    super.key,
    required this.actions,
    required this.nav,
  });

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: actions.picture,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerMenuHeader(title: 'Deinterlacing', onBack: nav.back),
        for (final choice in Deinterlacing.values)
          PlayerMenuRow(
            label: choice.label,
            selected: choice == actions.picture.deinterlacing,
            onTap: actions.canDeinterlace
                ? () => actions.picture.setDeinterlacing(choice)
                : null,
          ),
        PlayerMenuNote(
          actions.canDeinterlace
              ? 'Removes the comb-like lines that older broadcasts and discs '
                    'show when things move. Auto does so only for video marked '
                    'as interlaced; On can soften other video.'
              : deinterlacingUnavailable,
        ),
      ],
    ),
  );
}
