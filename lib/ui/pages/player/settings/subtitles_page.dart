import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../delay_row.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import '../track_labels.dart';
import 'settings_nav.dart';
import 'track_state.dart';

/// Subtitle tracks, beneath the way into their options, which a long list
/// would otherwise push out of sight.
class SubtitlesPage extends StatelessWidget {
  const SubtitlesPage({
    super.key,
    required this.player,
    required this.actions,
    required this.nav,
  });

  final Player player;
  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) {
    final captions = actions.captions;
    return TrackState(
      player: player,
      builder: (context, _, track) {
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
            PlayerMenuHeader(title: 'Subtitles', onBack: nav.back),
            PlayerMenuRow(
              icon: Icons.tune_rounded,
              label: 'Subtitle options',
              chevron: true,
              initial: nav.starts(PlayerSettingsPage.subtitleOptions),
              onTap: () => nav.go(PlayerSettingsPage.subtitleOptions),
            ),
            const PlayerMenuHeading('Track'),
            choice('Off', selected: !captions.enabled, onTap: captions.off),
            for (final t in captions.embedded)
              choice(
                subtitleLabel(t),
                selected:
                    captions.enabled &&
                    captions.selectedFile == null &&
                    track.subtitle.id == t.id,
                onTap: () => captions.chooseTrack(t),
              ),
            for (final f in captions.files)
              choice(
                f.label,
                value: f.ready ? null : f.status,
                selected:
                    captions.enabled && captions.selectedFile == f.file.index,
                onTap: f.failed
                    ? null
                    : () => captions.chooseFile(f.file.index),
              ),
          ],
        );
      },
    );
  }
}

/// How subtitles show, whichever track they come from.
class SubtitleOptionsPage extends StatelessWidget {
  const SubtitleOptionsPage({
    super.key,
    required this.actions,
    required this.nav,
  });

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlayerMenuHeader(title: 'Subtitle options', onBack: nav.back),
      DelayRow(
        label: 'Subtitle delay',
        value: actions.delay.subtitles,
        remembered: actions.delay.remembers,
        onChanged: actions.delay.setSubtitles,
      ),
    ],
  );
}
