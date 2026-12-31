import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'interactive.dart';
import 'surface.dart';

/// Floating circular pager; pointer-only, since keyboard focus already
/// scrolls the row to the focused tile.
class ShelfArrow extends StatelessWidget {
  const ShelfArrow({
    super.key,
    required this.visible,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool visible;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final floating = context.depth.of(SurfaceDepth.floating);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: Motion.hover,
        curve: Motion.change,
        child: ExcludeFocus(
          child: Tooltip(
            message: label,
            child: Interactive(
              onTap: onTap,
              semanticLabel: label,
              borderRadius: Radii.full,
              builder: (context, s) => DepthBox(
                style: s.pressed
                    ? floating.pressed(c.statePressed)
                    : s.hovered
                    ? floating.hovered()
                    : floating,
                radius: Radii.full,
                width: ControlHeights.touch,
                height: ControlHeights.touch,
                border: Border.all(color: c.borderStrong),
                child: Icon(
                  icon,
                  size: IconSizes.navigation,
                  color: c.foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
