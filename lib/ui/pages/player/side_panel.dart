import 'package:flutter/material.dart';

import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'player_layout.dart';

/// A panel as part of the player's frame: it fills the trailing edge from top
/// to bottom, with one line between it and the picture and its corners rounded
/// on that side. The surface reaches under a cut-out and its content stays clear of it, and of the keyboard.
class SidePanel extends StatelessWidget {
  const SidePanel({super.key, required this.child});

  final Widget child;

  /// Whether [context] is in one, where a panel's content needs no surface of
  /// its own.
  static bool holds(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Held>() != null;

  @override
  Widget build(BuildContext context) {
    // A phone on its side has little height: rows run on under the gesture
    // bar, and a cut-out is margin enough.
    final short = context.playerLayout.short;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.depth.of(SurfaceDepth.panel).fill,
        border: Border(left: BorderSide(color: context.colors.borderStrong)),
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(Radii.panel),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          left: false,
          bottom: !short,
          minimum: short
              ? const EdgeInsets.only(top: Space.s4, right: Space.s8)
              : context.clearOfEdges(0).copyWith(left: 0),
          child: _Held(child: child),
        ),
      ),
    );
  }
}

/// Around a player panel's content. In a [SidePanel] on a phone's side that
/// has the other edges seen to; what does not scroll there keeps clear of
/// [MediaQueryData.padding]'s bottom itself.
EdgeInsets playerPanelPadding(BuildContext context) {
  final layout = context.playerLayout;
  return layout.short && SidePanel.holds(context)
      ? const EdgeInsets.only(left: Space.s12)
      : EdgeInsets.all(layout.handheld ? Space.s12 : Space.s16);
}

class _Held extends InheritedWidget {
  const _Held({required super.child});

  @override
  bool updateShouldNotify(_Held old) => false;
}
