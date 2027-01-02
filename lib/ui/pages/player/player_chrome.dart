import 'package:flutter/material.dart';

import '../../../player/session.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'bar_visibility.dart';
import 'cancel_next.dart';
import 'deck/deck_heading.dart';
import 'deck/deck_scrim.dart';
import 'deck/player_deck.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'panel_slot.dart';
import 'player_panels.dart';
import 'player_layout.dart';
import 'skip_button.dart';
import 'up_next_slot.dart';

/// Everything drawn over the picture that comes and goes with activity:
/// the scrim, the heading, the deck, floating panels and the Up next card.
class PlayerChrome extends StatelessWidget {
  const PlayerChrome({
    super.key,
    required this.session,
    required this.actions,
    required this.ended,
  });

  final PlayerSession session;
  final PlayerActions actions;
  final bool ended;

  @override
  Widget build(BuildContext context) {
    final ui = PlayerUiScope.of(context);
    final layout = context.playerLayout;
    // Sheets cover the bars' controls; the bars step aside while one shows.
    final visible =
        ui.controlsVisible &&
        !ui.covered &&
        !(layout.barsYieldToPanels &&
            ui.panel != PlayerPanel.none &&
            !layout.settingsPopup(ui));
    final offers = !ended && !ui.covered && ui.panel == PlayerPanel.none;
    final queue = session.queue, local = actions.local;
    final duration = reduceMotion(context) ? Duration.zero : Motion.panel;
    Widget fade(Widget child) =>
        BarVisibility(visible: visible, duration: duration, child: child);
    final canAdvance = queue?.next != null || session.resolving;

    final stack = Stack(
      children: [
        if (layout.hasBars) ...[
          Positioned.fill(child: IgnorePointer(child: fade(const DeckScrim()))),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: fade(
              DeckHeading(
                item: session.current,
                fallbackTitle: session.request.subject.title,
                stream: local == null ? null : actions.controls.status,
                onBack: actions.minimize,
                onClose: local == null || !layout.input.canHover
                    ? null
                    : actions.close,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            // A phone's end screen needs the room, and has the controls that
            // still mean something.
            child: BarVisibility(
              visible: visible && !(ended && layout.input.isTouch),
              duration: duration,
              child: PlayerDeck(session: session, actions: actions),
            ),
          ),
        ],
        // Yields to an open panel, which occupies the same corner.
        // Shown on every layout: skipping an intro matters on phones too.
        if (local != null && offers)
          SkipSlot(controls: actions.controls, engine: local.engine),
        if (canAdvance && offers)
          if (layout.showUpNextCard)
            UpNextSlot(session: session, actions: actions)
          else if (local != null)
            AnimatedPositioned(
              duration: duration,
              curve: Motion.change,
              right:
                  context.clearOfEdges(Space.s24).right +
                  MediaQuery.paddingOf(context).right,
              bottom: context.offerClearance,
              child: CancelNext(controls: actions.controls),
            ),
        PanelSlot(
          popup: layout.settingsPopup(ui),
          clearance: ui.deckExtent + Space.s12,
          panel: openPlayerPanel(ui: ui, session: session, actions: actions),
        ),
      ],
    );
    // Any control over the picture, not the picture itself, which is above.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => ui.barsFocused = focused,
      child: stack,
    );
  }
}
