import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../../../player/sleep_timer.dart';
import '../../../components/interactive.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import '../player_value.dart';
import '../track_labels.dart';
import 'settings_nav.dart';
import 'track_state.dart';

/// The categories, each with its current choice, so most settings can be
/// read without opening them. Single settings belong in a category.
class SettingsRootPage extends ConsumerWidget {
  const SettingsRootPage({
    super.key,
    required this.player,
    required this.actions,
    required this.nav,
  });

  final Player player;
  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TrackState(
    player: player,
    builder: (context, tracks, track) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _subtitles(context, track),
        _audio(context, tracks, track),
        ListenableBuilder(
          listenable: actions.picture,
          builder: (context, _) => PlayerMenuRow(
            icon: Icons.aspect_ratio_rounded,
            label: 'Picture',
            value: actions.picture.size.label,
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.picture),
            onTap: () => nav.go(PlayerSettingsPage.picture),
          ),
        ),
        PlayerValue(
          stream: player.stream.rate,
          initial: player.state.rate,
          builder: (context, rate) => PlayerMenuRow(
            icon: Icons.speed_rounded,
            label: shortcutLabel(context, 'Playback speed (R)'),
            value: rateLabel(rate),
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.speed),
            onTap: () => nav.go(PlayerSettingsPage.speed),
          ),
        ),
        PlayerMenuRow(
          icon: Icons.bedtime_outlined,
          label: shortcutLabel(context, 'Sleep timer (Z)'),
          value: switch (ref.watch(sleepTimerProvider)) {
            null => 'Off',
            SleepTimer(endOfItem: true) => 'End of video',
            SleepTimer(:final endsAt?) =>
              '${endsAt.difference(DateTime.now()).inMinutes + 1} min left',
            _ => 'On',
          },
          chevron: true,
          initial: nav.starts(PlayerSettingsPage.sleep),
          onTap: () => nav.go(PlayerSettingsPage.sleep),
        ),
        PlayerMenuRow(
          icon: Icons.more_horiz_rounded,
          label: 'More',
          chevron: true,
          initial: nav.starts(PlayerSettingsPage.more),
          onTap: () => nav.go(PlayerSettingsPage.more),
        ),
      ],
    ),
  );

  Widget _subtitles(BuildContext context, Track track) {
    final captions = actions.captions;
    final count =
        captions.embedded.length +
        captions.files.where((f) => !f.failed).length;
    return PlayerMenuRow(
      icon: Icons.subtitles_outlined,
      label: shortcutLabel(context, 'Subtitles (V)'),
      value: !captions.active
          ? (count == 0 ? 'None' : '$count available')
          : captions.selected != null
          ? captions.selected!.ready
                ? captions.selected!.label
                : '${captions.selected!.label} · ${captions.selected!.status}'
          : isRealTrack(track.subtitle.id)
          ? subtitleLabel(track.subtitle)
          : 'On',
      scrollValue: captions.active,
      chevron: true,
      initial: nav.starts(PlayerSettingsPage.subtitles, first: true),
      onTap: () => nav.go(PlayerSettingsPage.subtitles),
    );
  }

  Widget _audio(BuildContext context, Tracks tracks, Track track) {
    final chosen = isRealTrack(track.audio.id);
    final count = realAudio(tracks).length;
    return PlayerMenuRow(
      icon: Icons.audiotrack_outlined,
      label: shortcutLabel(context, 'Audio (A)'),
      value: chosen
          ? audioLabel(track.audio)
          : count == 0
          ? 'None'
          : '$count available',
      scrollValue: chosen,
      chevron: true,
      initial: nav.starts(PlayerSettingsPage.audio),
      onTap: () => nav.go(PlayerSettingsPage.audio),
    );
  }
}
