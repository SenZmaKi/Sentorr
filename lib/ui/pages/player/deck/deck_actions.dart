import 'package:flutter/material.dart';

import '../../../../player/session.dart';
import '../../../components/devices/move_button.dart';
import '../../../components/download_button.dart';
import '../../../components/menu.dart';
import '../../../components/player_control.dart';
import '../../../shared/picture_in_picture.dart';
import '../../../shared/screen_rotation.dart';
import '../../../shared/theme/theme.dart';
import '../captions_control.dart';
import '../player_actions.dart';
import '../player_layout.dart';
import '../player_ui.dart';
import '../remote_focus.dart';
import '../remote_scope.dart';
import 'deck_fit.dart';
import 'deck_group.dart';
import 'deck_more.dart';

/// What can be done about what plays, in up to two groups: about the title
/// first, then how it is shown. What [width] has no room for is under More.
class DeckActions extends StatelessWidget {
  const DeckActions({
    super.key,
    required this.width,
    required this.session,
    required this.actions,
    this.stacked = false,
  });

  /// Under the transport, which then has Rotate beside it.
  final bool stacked;

  final double width;
  final PlayerSession session;
  final PlayerActions actions;

  static int _fixed(
    PlayerSession session,
    PlayerActions actions, {
    required bool touch,
  }) =>
      // Captions and settings, then what the input adds: full screen for a
      // finger, a television's devices, and the download where it is no row
      // under More.
      2 +
      (touch
          ? (actions.local == null ? 0 : 1)
          : (session.current == null ? 0 : 1)) +
      (actions.ui.remote ? 1 : 0);

  /// The least width that leaves nothing out of reach. A finger always gets
  /// four: with nothing to fill the screen with, another control stands in.
  static double least(
    PlayerSession session,
    PlayerActions actions, {
    required bool touch,
  }) {
    final controls = touch ? 4 : _fixed(session, actions, touch: false) + 1;
    return controls * PlayerMetrics.control + DeckGroup.ends;
  }

  @override
  Widget build(BuildContext context) {
    final ui = PlayerUiScope.of(context), layout = context.playerLayout;
    final item = session.current, local = actions.local;
    // A pointer has it in the heading, and a remote has Back.
    final touch = layout.input.isTouch, stops = local != null && touch;
    final download = touch ? item : null;
    final fit = fitDeck(
      width: width,
      fixed: _fixed(session, actions, touch: touch),
      more: stops || download != null,
      available: {
        if (local != null) DeckOption.torrents,
        // A television reads them on the title's page, has one screen, always
        // filled, and nothing to pop out over.
        if (!layout.remote) ...{
          DeckOption.reviews,
          if (local != null) ...{
            if (!touch) DeckOption.fullscreen,
            if (!stacked && ScreenRotation.supported(context))
              DeckOption.rotate,
            if (PictureInPicture.instance.supported) DeckOption.popOut,
          },
        },
      },
    );
    bool has(DeckOption c) => fit.shown.contains(c);
    final title = [
      if (item != null && !touch)
        ValueListenableBuilder(
          valueListenable: actions.controls.status,
          builder: (context, status, _) => DownloadButton(
            item: item,
            playing: local != null,
            playingFrom: status?.peer,
          ),
        ),
      if (has(DeckOption.torrents))
        RemoteAnchor(
          RemoteSpot.torrents,
          child: PlayerControl(
            icon: Icons.swap_horiz_rounded,
            tooltip: 'Torrents (t)',
            selected: ui.panel == PlayerPanel.torrents,
            onPressed: local?.toggleTorrents,
          ),
        ),
      if (has(DeckOption.reviews))
        PlayerControl(
          icon: Icons.rate_review_outlined,
          tooltip: 'Reviews (e)',
          selected: ui.panel == PlayerPanel.reviews,
          onPressed: () => ui.toggle(PlayerPanel.reviews),
        ),
    ];
    final showing = [
      if (layout.remote) const MoveButton(inPlayer: true),
      CaptionsControl(actions: actions),
      RemoteAnchor(
        RemoteSpot.settings,
        child: PlayerControl(
          icon: Icons.settings_outlined,
          tooltip: 'Settings (s)',
          selected: ui.panel == PlayerPanel.settings,
          onPressed: () => ui.toggle(PlayerPanel.settings),
        ),
      ),
      if (stops || download != null || fit.overflow.isNotEmpty)
        DeckMore(
          controls: fit.overflow,
          ui: ui,
          actions: actions,
          download: download,
          extra: [
            if (stops)
              MenuAction(
                'Stop and close',
                icon: Icons.close_rounded,
                onPressed: actions.close,
              ),
          ],
        ),
      if (has(DeckOption.popOut))
        PlayerControl(
          icon: Icons.picture_in_picture_alt_rounded,
          tooltip: 'Pop out (o)',
          onPressed: actions.popOut,
        ),
      if (has(DeckOption.rotate))
        PlayerControl(
          icon: Icons.screen_rotation_rounded,
          tooltip: 'Rotate',
          onPressed: () => actions.rotate(MediaQuery.orientationOf(context)),
        ),
      if (stops || has(DeckOption.fullscreen))
        PlayerControl(
          icon: ui.fullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          tooltip: ui.fullscreen ? 'Exit full screen (f)' : 'Full screen (f)',
          onPressed: actions.toggleFullscreen,
        ),
    ];
    if (!fit.split || title.isEmpty) {
      return DeckGroup(children: [...title, ...showing]);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: deckGap,
      children: [
        DeckGroup(children: title),
        DeckGroup(children: showing),
      ],
    );
  }
}
