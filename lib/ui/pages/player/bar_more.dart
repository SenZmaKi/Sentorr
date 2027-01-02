import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../components/menu.dart';
import '../../components/player_control.dart';
import 'bar_fit.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'queue_list.dart';

/// The bar's overflow: the [controls] it had no room for, as a menu (a
/// bottom sheet on a touch phone), so every action stays reachable.
class BarMore extends StatelessWidget {
  const BarMore({
    super.key,
    required this.controls,
    required this.ui,
    required this.actions,
    required this.queue,
    this.resolving = false,
  });

  final List<BarControl> controls;
  final PlayerUi ui;
  final PlayerActions actions;
  final PlayQueue? queue;
  final bool resolving;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: actions.controls.captions,
    builder: (context, _) => ActionMenu(
      title: 'More',
      actions: [for (final c in controls) _action(context, c)],
      builder: (context, menu) => PlayerControl(
        icon: Icons.more_vert_rounded,
        tooltip: 'More',
        selected: menu.isOpen,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    ),
  );

  MenuAction _action(BuildContext context, BarControl c) => switch (c) {
    BarControl.rotate => MenuAction(
      'Rotate',
      icon: Icons.screen_rotation_rounded,
      onPressed: () => actions.rotate(MediaQuery.orientationOf(context)),
    ),
    BarControl.fullscreen => MenuAction(
      ui.fullscreen ? 'Exit full screen' : 'Full screen',
      icon: ui.fullscreen
          ? Icons.fullscreen_exit_rounded
          : Icons.fullscreen_rounded,
      onPressed: actions.toggleFullscreen,
    ),
    BarControl.settings => MenuAction(
      'Settings (s)',
      icon: Icons.settings_outlined,
      onPressed: () => ui.toggle(PlayerPanel.settings),
    ),
    BarControl.episodes => MenuAction(
      queueLabel(queue?.kind),
      icon: Icons.video_library_outlined,
      onPressed: () => ui.toggle(PlayerPanel.queue),
    ),
    BarControl.next => MenuAction(
      resolving && queue?.next == null
          ? 'Checking next episode…'
          : queue?.next == null && queue?.canExtend != true
          ? 'No next episode'
          : 'Next',
      icon: resolving && queue?.next == null
          ? Icons.hourglass_empty_rounded
          : Icons.skip_next_rounded,
      stayOpen: resolving,
      onPressed: queue?.next != null || queue?.canExtend == true
          ? actions.next
          : () {},
    ),
    BarControl.captions => MenuAction(
      actions.controls.captions.value.file != null
          ? 'Captions · ${actions.controls.captions.value.status}'
          : 'Captions',
      icon: Icons.closed_caption_outlined,
      onPressed: actions.toggleSubtitles,
    ),
    BarControl.reviews => MenuAction(
      'Reviews',
      icon: Icons.rate_review_outlined,
      onPressed: () => ui.toggle(PlayerPanel.reviews),
    ),
    BarControl.torrents => MenuAction(
      'Torrents',
      icon: Icons.swap_horiz_rounded,
      onPressed: () => actions.local?.toggleTorrents(),
    ),
    BarControl.previous => MenuAction(
      actions.controls.pastStart ? 'Restart' : 'Previous',
      icon: Icons.skip_previous_rounded,
      onPressed: actions.previous,
    ),
    BarControl.popOut => MenuAction(
      'Pop out (o)',
      icon: Icons.picture_in_picture_alt_rounded,
      onPressed: actions.popOut,
    ),
    BarControl.volume => MenuAction(
      'Mute or unmute',
      icon: Icons.volume_up_rounded,
      onPressed: actions.toggleMute,
    ),
  };
}
