import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/models.dart';
import '../../../components/download_control.dart';
import '../../../components/menu.dart';
import '../../../components/player_control.dart';
import 'deck_fit.dart';
import '../player_actions.dart';
import '../player_ui.dart';

/// The deck's overflow: the [controls] it had no room for, as a menu (a
/// bottom sheet on a touch phone), so every action stays reachable.
class DeckMore extends StatefulWidget {
  const DeckMore({
    super.key,
    required this.controls,
    required this.ui,
    required this.actions,
    this.download,
    this.extra = const [],
  });

  final List<DeckOption> controls;

  /// Listed first, where its download has no control of its own.
  final PlaybackItem? download;

  /// Listed last: what has no control of its own there.
  final List<MenuAction> extra;
  final PlayerUi ui;
  final PlayerActions actions;

  @override
  State<DeckMore> createState() => _DeckMoreState();
}

class _DeckMoreState extends State<DeckMore> {
  PlayerUi get ui => widget.ui;
  PlayerActions get actions => widget.actions;

  /// The download's own choices, which follow the menu that led to them.
  AdaptiveMenuController? _downloads;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: actions.controls.status,
    builder: (_, status, _) => Consumer(
      builder: (_, ref, _) {
        final item = widget.download;
        final download = item == null
            ? null
            : DownloadControl.of(
                context,
                ref,
                item,
                playing: actions.local != null,
                playingFrom: status?.peer,
              );
        final menu = ActionMenu(
          title: 'More',
          actions: [
            if (download != null)
              MenuAction(
                download.label,
                icon: download.icon,
                onPressed: () {
                  if (download.start case final start?) return start();
                  if (download.actions.isNotEmpty) _downloads?.open();
                },
              ),
            for (final c in widget.controls) _action(context, c),
            ...widget.extra,
          ],
          builder: (context, menu) => PlayerControl(
            icon: Icons.more_vert_rounded,
            tooltip: 'More',
            selected: menu.isOpen,
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        );
        if (download == null) return menu;
        return Stack(
          children: [
            // Behind, so it opens from the same place.
            Positioned.fill(
              child: ActionMenu(
                title: download.label,
                actions: download.actions,
                builder: (context, menu) {
                  _downloads = menu;
                  return const SizedBox.expand();
                },
              ),
            ),
            menu,
          ],
        );
      },
    ),
  );

  MenuAction _action(BuildContext context, DeckOption c) => switch (c) {
    DeckOption.rotate => MenuAction(
      'Rotate',
      icon: Icons.screen_rotation_rounded,
      onPressed: () => actions.rotate(MediaQuery.orientationOf(context)),
    ),
    DeckOption.fullscreen => MenuAction(
      ui.fullscreen ? 'Exit full screen' : 'Full screen',
      icon: ui.fullscreen
          ? Icons.fullscreen_exit_rounded
          : Icons.fullscreen_rounded,
      onPressed: actions.toggleFullscreen,
    ),
    DeckOption.reviews => MenuAction(
      'Reviews',
      icon: Icons.rate_review_outlined,
      onPressed: () => ui.toggle(PlayerPanel.reviews),
    ),
    DeckOption.torrents => MenuAction(
      'Torrents',
      icon: Icons.swap_horiz_rounded,
      onPressed: () => actions.local?.toggleTorrents(),
    ),
    DeckOption.popOut => MenuAction(
      'Pop out (o)',
      icon: Icons.picture_in_picture_alt_rounded,
      onPressed: actions.popOut,
    ),
  };
}
