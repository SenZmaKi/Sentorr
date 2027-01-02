import 'package:flutter/material.dart';

import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import 'panel_slot.dart';
import 'player_layout.dart';
import 'side_panel.dart';

/// Where there is room ([PanelPlacement.docked]) the open panel is a sidebar:
/// the picture gives up that much of the player rather than being covered.
/// Elsewhere it passes [child] through and [PanelSlot] places the panel over
/// the picture.
class PlayerDock extends StatefulWidget {
  const PlayerDock({super.key, required this.panel, required this.child});

  /// The open panel; null when none is.
  final SlotPanel? panel;

  /// The picture and everything drawn over it.
  final Widget child;

  @override
  State<PlayerDock> createState() => _PlayerDockState();
}

class _PlayerDockState extends State<PlayerDock> {
  /// Kept while it slides away.
  SlotPanel? _last;

  // Measured here, as the layout's own size is only told apart by class.
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _build(context, box.maxWidth));

  Widget _build(BuildContext context, double across) {
    final layout = context.playerLayout;
    final open = layout.panels == PanelPlacement.docked ? widget.panel : null;
    // A television's picture is costly to resize by the frame, and focus has to
    // find the controls where they will stay.
    final still = reduceMotion(context) || layout.remote;
    final shown = _last = open ?? (still ? null : _last);
    // At most half the player, so the picture keeps the larger share.
    final width = shown == null
        ? 0.0
        : layout.panelWidth(shown.width, across / 2);
    return TweenAnimationBuilder(
      tween: Tween(end: open == null ? 0.0 : width),
      duration: still ? Duration.zero : Motion.panel,
      curve: Motion.change,
      onEnd: () {
        if (mounted && open == null && _last != null) {
          setState(() => _last = null);
        }
      },
      // The picture keeps its place in the tree, so opening never rebuilds it.
      child: widget.child,
      builder: (context, taken, child) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              // The sidebar has the edge a cut-out is at.
              removeRight: taken > 0,
              child: child!,
            ),
          ),
          SizedBox(
            width: taken,
            child: shown == null
                ? null
                : IgnorePointer(
                    ignoring: open == null,
                    child: ExcludeFocus(
                      excluding: open == null,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: width,
                          maxWidth: width,
                          child: PageFocus(
                            key: shown.child.key,
                            autofocus: true,
                            child: SidePanel(child: shown.child),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
