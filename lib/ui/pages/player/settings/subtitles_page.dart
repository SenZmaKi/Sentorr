import 'package:flutter/material.dart';

import '../../../shared/layout/adaptive.dart';
import '../load_subtitle_row.dart';
import '../menu_rows.dart';
import '../picture_subtitles_notice.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'settings_nav.dart';
import 'track_state.dart';

/// Subtitle tracks, beneath the ways to add one and into their options,
/// which a long list would otherwise push out of sight.
class SubtitlesPage extends StatelessWidget {
  const SubtitlesPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final controls = actions.controls;
    return TrackState(
      controls: controls,
      builder: (context, tracks) {
        final captions = controls.captions.value;
        Widget choice(
          String label, {
          required bool selected,
          required VoidCallback? onTap,
          String? value,
        }) => PlayerMenuRow(
          label: label,
          scrollLabel: true,
          value: value,
          selected: selected,
          initial: !nav.returned && selected,
          onTap: onTap,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayerMenuRow(
              icon: Icons.tune_rounded,
              label: 'Subtitle options',
              chevron: true,
              initial: nav.starts(PlayerSettingsPage.subtitleOptions),
              onTap: () => nav.go(PlayerSettingsPage.subtitleOptions),
            ),
            // A television seldom has an app to choose files with.
            if (actions.local case final local?
                when context.input != InputMode.remote)
              LoadSubtitleRow(actions: local),
            if (actions.local case final local? when captions.enabled)
              PictureSubtitlesNotice(actions: local),
            const PlayerMenuHeading('Track'),
            choice(
              'Off',
              selected: !captions.enabled,
              onTap: () => controls.setCaptions(false),
            ),
            for (final t in captions.tracks)
              choice(
                t.label,
                value: t.ready ? null : t.status,
                selected:
                    captions.enabled &&
                    t.id == (captions.fileId ?? tracks.captions?.id),
                onTap: t.failed ? null : () => controls.chooseCaptions(t.id),
              ),
          ],
        );
      },
    );
  }
}
