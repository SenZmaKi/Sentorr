import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/playback_controls.dart';
import '../../../../player/sleep_timer.dart';
import '../../../components/interactive.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'more_page.dart';
import 'settings_nav.dart';
import 'track_state.dart';

/// The categories, each with its current choice, so most settings can be
/// read without opening them. Single settings belong in a category.
class SettingsRootPage extends ConsumerWidget {
  const SettingsRootPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TrackState(
    controls: actions.controls,
    builder: (context, tracks) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _subtitles(context, tracks),
        _audio(context, tracks),
        if (actions.local?.picture case final picture?)
          ListenableBuilder(
            listenable: picture,
            builder: (context, _) => PlayerMenuRow(
              icon: Icons.aspect_ratio_rounded,
              label: 'Picture',
              value: picture.size.label,
              chevron: true,
              initial: nav.starts(PlayerSettingsPage.picture),
              onTap: () => nav.go(PlayerSettingsPage.picture),
            ),
          ),
        ValueListenableBuilder(
          valueListenable: actions.controls.speed,
          builder: (context, rate, _) => PlayerMenuRow(
            icon: Icons.speed_rounded,
            label: shortcutLabel(context, 'Playback speed (R)'),
            value: rateLabel(rate),
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.speed),
            onTap: () => nav.go(PlayerSettingsPage.speed),
          ),
        ),
        // It would end with this app, long before the other device sleeps.
        if (actions.local != null)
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
        if (MorePage.offers(context, actions))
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

  Widget _subtitles(BuildContext context, PlaybackTracks tracks) {
    final captions = actions.controls.captions.value;
    final count = captions.usable;
    return PlayerMenuRow(
      icon: Icons.subtitles_outlined,
      label: shortcutLabel(context, 'Subtitles (V)'),
      value: !captions.active
          ? (count == 0 ? 'None' : '$count available')
          : switch (captions.file) {
              final file? when file.ready => file.label,
              final file? => '${file.label} · ${file.status}',
              null => tracks.captions?.label ?? 'On',
            },
      scrollValue: captions.active,
      chevron: true,
      initial: nav.starts(PlayerSettingsPage.subtitles, first: true),
      onTap: () => nav.go(PlayerSettingsPage.subtitles),
    );
  }

  Widget _audio(BuildContext context, PlaybackTracks tracks) {
    final playing = tracks.playing;
    final count = tracks.audio.length;
    return PlayerMenuRow(
      icon: Icons.audiotrack_outlined,
      label: shortcutLabel(context, 'Audio (A)'),
      value: playing?.label ?? (count == 0 ? 'None' : '$count available'),
      scrollValue: playing != null,
      chevron: true,
      initial: nav.starts(PlayerSettingsPage.audio),
      onTap: () => nav.go(PlayerSettingsPage.audio),
    );
  }
}
