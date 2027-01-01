import 'package:flutter/material.dart';

import '../../../player/session.dart';
import '../../components/devices/move_button.dart';
import '../../components/motion.dart';
import '../../components/surface.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'bottom_bar.dart';
import 'bar_visibility.dart';
import 'cancel_next.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'top_bar.dart';
import 'panel_slot.dart';
import 'player_panels.dart';
import 'player_layout.dart';
import 'skip_button.dart';
import 'up_next_slot.dart';

/// Everything drawn over the picture that comes and goes with activity:
/// scrims, top and bottom bars, floating panels and the Up next card.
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
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: fade(
            _BarBackdrop(
              top: true,
              child: TopBar(
                item: session.current,
                fallbackTitle: session.request.subject.title,
                stream: actions.controls.status,
                onBack: actions.minimize,
                onClose: local == null ? null : actions.close,
                devicePicker: const MoveButton(
                  inPlayer: true,
                  padding: EdgeInsets.only(right: Space.s8),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: fade(
            _BarBackdrop(
              top: false,
              child: BottomBar(
                actions: actions,
                queue: queue,
                resolving: session.resolving,
              ),
            ),
          ),
        ),
        // Yields to an open panel, which occupies the same corner.
        // Shown on every layout: skipping an intro matters on phones too.
        if (local != null && offers)
          SkipSlot(controls: actions.controls, engine: local.engine),
        if (canAdvance && offers)
          if (layout.showUpNextCard)
            UpNextSlot(session: session, actions: actions)
          else if (local != null)
            Positioned(
              right:
                  context.clearOfEdges(Space.s24).right +
                  MediaQuery.paddingOf(context).right,
              bottom: layout.barClearance(
                floatingBars: context.player.floatingBars,
              ),
              child: CancelNext(controls: actions.controls),
            ),
        PanelSlot(
          popup: layout.settingsPopup(ui),
          floatingBars: context.player.floatingBars,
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

/// What a bar sits on. Dark: a fade over the picture, edge to edge. Light:
/// a floating light surface inset from the edges, so dark controls stay
/// legible over any picture.
class _BarBackdrop extends StatelessWidget {
  const _BarBackdrop({required this.top, required this.child});

  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.player;
    final layout = context.playerLayout;
    if (colors.floatingBars) {
      return SafeArea(
        top: top,
        bottom: !top,
        child: Padding(
          padding: context.clearOfEdges(Space.s12),
          child: DepthBox(
            style: context.depth.of(SurfaceDepth.floating),
            radius: Radii.panel,
            border: Border.all(color: context.colors.borderStrong),
            padding: EdgeInsets.only(top: top ? 0 : Space.s8),
            child: child,
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: top ? Alignment.bottomCenter : Alignment.topCenter,
          end: top ? Alignment.topCenter : Alignment.bottomCenter,
          colors: top
              ? [colors.scrim.withValues(alpha: 0), colors.scrim]
              : colors.artworkFade,
        ),
      ),
      child: SafeArea(
        top: top,
        bottom: !top,
        child: Padding(
          // Room for the fade to reach clear before the bar's content.
          padding: top
              ? EdgeInsets.only(bottom: layout.topFade)
              : EdgeInsets.only(top: layout.bottomFade),
          child: child,
        ),
      ),
    );
  }
}
