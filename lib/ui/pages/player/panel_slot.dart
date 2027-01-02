import 'package:flutter/material.dart';

import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import 'focus_current.dart';
import 'player_dock.dart';
import 'player_layout.dart';
import 'side_panel.dart';

/// One open player panel, with the width it would like.
typedef SlotPanel = ({Widget child, double width});

/// Where the open panel lies over the picture, by [PanelPlacement]: settings
/// as a card floating above the deck's trailing end, a [SidePanel], or a
/// full-width bottom sheet on a phone held upright. Elsewhere [PlayerDock] sets
/// it beside the picture instead. Panels get a bounded height and scroll within
/// it; switching panels crossfades.
class PanelSlot extends StatelessWidget {
  const PanelSlot({
    super.key,
    required this.panel,
    required this.clearance,
    this.popup = false,
  });

  /// Null when no panel is open.
  final SlotPanel? panel;

  /// What the deck beneath a floating panel takes.
  final double clearance;
  final bool popup;

  @override
  Widget build(BuildContext context) {
    final layout = context.playerLayout;
    final duration = reduceMotion(context) ? Duration.zero : Motion.panel;
    final placement = popup ? PanelPlacement.floating : layout.panels;
    final alignment = switch (placement) {
      PanelPlacement.bottomSheet => Alignment.bottomCenter,
      PanelPlacement.sideSheet ||
      PanelPlacement.docked => Alignment.centerRight,
      PanelPlacement.floating => Alignment.bottomRight,
    };
    final panel = this.panel;
    final side = placement == PanelPlacement.sideSheet;
    final content = LayoutBuilder(
      builder: (context, box) => AnimatedSwitcher(
        duration: duration,
        switchInCurve: Motion.enter,
        switchOutCurve: Motion.change,
        layoutBuilder: (current, previous) =>
            FocusCurrent(current, previous, alignment: alignment),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: side ? kAlwaysCompleteAnimation : animation,
          child: SlideTransition(
            position: Tween(
              begin: side ? const Offset(1, 0) : const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: panel == null
            ? const SizedBox.shrink(key: ValueKey('none'))
            : KeyedSubtree(
                key: panel.child.key,
                child: SizedBox(
                  width: layout.panelWidth(panel.width, box.maxWidth),
                  height: side ? box.maxHeight : null,
                  child: PageFocus(
                    autofocus: true,
                    child: side ? SidePanel(child: panel.child) : panel.child,
                  ),
                ),
              ),
      ),
    );
    final height = MediaQuery.sizeOf(context).height;
    // The player sits above the app's Scaffold, so it lifts panels over the
    // keyboard itself (the torrents panel has a search field).
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return switch (placement) {
      // [PlayerDock] places it beside the picture instead.
      PanelPlacement.docked => const SizedBox.shrink(),
      PanelPlacement.floating => Positioned(
        left: Space.s16,
        right: Space.s16,
        bottom: keyboard + clearance,
        top: Space.s16,
        child: SafeArea(child: content),
      ),
      PanelPlacement.sideSheet => Positioned.fill(
        child: ClipRect(child: content),
      ),
      PanelPlacement.bottomSheet => Positioned(
        left: 0,
        right: 0,
        bottom: keyboard,
        // The top quarter stays picture, to tap away the sheet.
        top: keyboard > 0 ? 0 : height * PlayerLayout.aboveSheet,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.all(Space.s8),
          child: content,
        ),
      ),
    };
  }
}
