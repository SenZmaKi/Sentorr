import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'focus_tooltip.dart';
import 'interactive.dart';

/// Flat circular control in the player bar: clear at rest so the picture
/// shows through, with an overlay wash on hover and press. Always labelled.
class PlayerControl extends StatelessWidget {
  const PlayerControl({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.child,
    this.showTooltip = true,
    this.detail,
    this.size,
    this.fill,
    this.ink,
  });

  /// A resting face and the glyph on it, for a control that stands alone
  /// over the picture; clear otherwise.
  final Color? fill, ink;

  /// Diameter of the control, [sizeOf] unless given; cramped surfaces like the
  /// docked card go smaller. The icon follows [PlayerIconSize], at most half of
  /// it.
  final double? size;

  static double sizeOf(BuildContext context) => context.input.isTouch
      ? PlayerMetrics.controlTouch
      : PlayerMetrics.control;

  /// Off when a richer hover card already explains the control.
  final bool showTooltip;

  final IconData icon;

  /// Also the accessible name. Include the shortcut where one exists.
  final String tooltip;
  final VoidCallback? onPressed;

  /// Spoken after [tooltip], e.g. the episode a control leads to.
  final String? detail;

  /// A toggled-on state, e.g. captions on: marked by a bar under the icon,
  /// not by color alone.
  final bool selected;

  /// Replaces the icon, e.g. for an animated glyph.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final label = shortcutLabel(context, tooltip);
    final size = this.size ?? sizeOf(context);
    final height = this.size == null ? PlayerMetrics.control : size;
    // Touch draws the press wash at the icon button face inside the
    // full target, as elsewhere in the app; a pointer's hover fills it.
    final face = context.input.isTouch && fill == null
        ? math.min(size, context.density.iconFace)
        : size;
    final control = Interactive(
      onTap: onPressed,
      semanticLabel: [label, ?detail].join(', '),
      selected: selected,
      borderRadius: Radii.full,
      focusColor: context.player.focus,
      builder: (context, s) => SizedBox(
        width: size,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedContainer(
              duration: Motion.hover,
              curve: Motion.change,
              width: face,
              height: face,
              foregroundDecoration: BoxDecoration(
                shape: BoxShape.circle,
                // A light face takes its wash from the glyph on it.
                color: ink != null
                    ? ink!.withValues(
                        alpha: s.pressed
                            ? 0.24
                            : s.hovered
                            ? 0.12
                            : 0,
                      )
                    : s.pressed
                    ? context.player.statePressed
                    : s.hovered
                    ? context.player.stateHover
                    : context.player.stateHover.clear,
              ),
              decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
            ),
            IconTheme(
              data: IconThemeData(
                size: math.min(PlayerIconSize.of(context), size / 2),
                color: s.enabled
                    ? ink ?? context.player.foreground
                    : context.player.inactiveTrack,
              ),
              child: child ?? Icon(icon),
            ),
            Positioned(
              bottom: (height - size) / 2 + 9 * size / PlayerMetrics.control,
              child: AnimatedContainer(
                duration: Motion.hover,
                curve: Motion.change,
                width: selected ? 16 : 0,
                height: Borders.focus,
                decoration: BoxDecoration(
                  color: context.player.foreground,
                  borderRadius: BorderRadius.circular(Radii.full),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!showTooltip) return control;
    return context.input == InputMode.remote
        ? FocusTooltip(
            message: label,
            // Clear of the seek bar above the buttons.
            offset: PlayerMetrics.control,
            child: control,
          )
        : Tooltip(message: label, child: control);
  }
}

/// Glyph size for the player's controls, set by the player for its size
/// (smaller on phones), so every control in it agrees.
class PlayerIconSize extends InheritedWidget {
  const PlayerIconSize({super.key, required this.size, required super.child});

  final double size;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerIconSize>()?.size ??
      PlayerMetrics.icon;

  @override
  bool updateShouldNotify(PlayerIconSize old) => old.size != size;
}
