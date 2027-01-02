import 'package:flutter/material.dart';

import '../../../components/interactive.dart';
import '../../../components/player_control.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';

/// Height of a group's surface and of what stands beside it. A remote's focus
/// ring needs the surface to show around the control it is on.
double deckHeight(BuildContext context) =>
    PlayerControl.sizeOf(context) + _pad(context) * 2;

/// What a finger can press above and below the surface.
double _reach(BuildContext context) =>
    (PlayerMetrics.control - PlayerControl.sizeOf(context)) / 2;

double _pad(BuildContext context) =>
    context.input == InputMode.remote ? Space.s4 : 0;

/// Related controls sharing one surface.
class DeckGroup extends StatelessWidget {
  const DeckGroup({super.key, required this.children});

  final List<Widget> children;

  /// What the group adds to the width of its controls.
  static const ends = Space.s4 * 2;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        top: _reach(context),
        bottom: _reach(context),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.player.controlGroup,
            borderRadius: BorderRadius.circular(Radii.full),
          ),
        ),
      ),
      Padding(
        padding: EdgeInsets.symmetric(
          horizontal: ends / 2,
          vertical: _pad(context),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    ],
  );
}

/// A control of its own beside the groups, named in words where there is room.
class DeckButton extends StatelessWidget {
  const DeckButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.labelled = true,
  });

  final IconData icon;
  final String label;

  /// Spoken instead of [label].
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final bool labelled;

  static double _inset(BuildContext context) =>
      context.input.isTouch ? Space.s12 : Space.s16;

  static TextStyle _style(BuildContext context) => context.type.label;

  /// Width with its words.
  static double widthOf(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: _style(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble() +
        _inset(context) * 2 +
        IconSizes.control +
        Space.s8;
  }

  @override
  Widget build(BuildContext context) {
    final player = context.player;
    if (!labelled) {
      return PlayerControl(
        icon: icon,
        tooltip: label,
        detail: semanticLabel,
        fill: player.controlGroup,
        size: context.input.isTouch ? null : deckHeight(context),
        onPressed: onPressed,
      );
    }
    return Interactive(
      onTap: onPressed,
      semanticLabel: semanticLabel ?? label,
      borderRadius: Radii.full,
      focusColor: player.focus,
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        curve: Motion.change,
        height: deckHeight(context),
        margin: EdgeInsets.symmetric(vertical: _reach(context)),
        padding: EdgeInsets.symmetric(horizontal: _inset(context)),
        decoration: BoxDecoration(
          color: s.pressed || s.hovered
              ? player.statePressed
              : player.controlGroup,
          borderRadius: BorderRadius.circular(Radii.full),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.s8,
          children: [
            Icon(icon, size: IconSizes.control, color: player.foreground),
            Text(
              label,
              maxLines: 1,
              style: _style(context).copyWith(color: player.foreground),
            ),
          ],
        ),
      ),
    );
  }
}
