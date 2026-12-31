import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'interactive.dart';
import 'surface.dart';

/// Rail destination: icon over a short label in one square target. The
/// rail draws the selection pill behind it; selected items also switch to
/// the filled icon, so state is not carried by the pill alone.
class RailNavItem extends StatelessWidget {
  const RailNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.bounds,
  });

  /// From [sizeFor], with a TV remote; otherwise [size] square.
  final Size? bounds;

  static const double size = 56;

  static TextStyle _style(BuildContext context) => context.type.caption
      .copyWith(fontWeight: FontWeight.w500, fontSize: 11, height: 14 / 11);

  /// What each item takes for the longest of [labels] to fit. Only a TV
  /// remote's text outgrows [size]; far enough beyond, labels shrink to fit
  /// rather than the rail taking the page's room.
  static Size sizeFor(BuildContext context, Iterable<String> labels) {
    if (context.input != InputMode.remote) return const Size.square(size);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var width = 0.0, height = 0.0;
    for (final label in labels) {
      painter
        ..text = TextSpan(text: label, style: _style(context))
        ..layout();
      width = math.max(width, painter.width);
      height = math.max(height, painter.height);
    }
    painter.dispose();
    return Size(
      (width.ceilToDouble() + Space.s8).clamp(size, size * 1.5),
      math.max(size, _icon + Space.s4 + height.ceilToDouble() + Space.s8),
    );
  }

  static const double _icon = IconSizes.navigation - 2;

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = bounds ?? const Size.square(size);
    return Interactive(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      borderRadius: Radii.card,
      builder: (context, s) {
        final fg = selected || s.hovered ? c.foreground : c.foregroundMuted;
        final text = Text(
          label,
          maxLines: 1,
          style: _style(context).copyWith(color: fg),
        );
        return AnimatedContainer(
          duration: Motion.hover,
          decoration: BoxDecoration(
            color: !selected && s.hovered ? c.stateHover : c.stateHover.clear,
            borderRadius: BorderRadius.circular(Radii.card),
          ),
          child: SizedBox.fromSize(
            size: box,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: _icon, color: fg),
                const SizedBox(height: Space.s4),
                if (bounds == null)
                  text
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.s4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: text),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Segmented tabs on an inset well; active segment is raised.
class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
  });

  final T value;
  final Map<T, String> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = context.depth;
    return DepthBox(
      style: d.of(SurfaceDepth.inset),
      radius: Radii.control + 2,
      padding: const EdgeInsets.all(Space.s2 + 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final MapEntry(:key, value: label) in segments.entries)
            Interactive(
              selected: key == value,
              semanticLabel: label,
              onTap: () => onChanged(key),
              builder: (context, s) {
                final active = key == value;
                return DepthBox(
                  style: active
                      ? d.of(SurfaceDepth.raised)
                      : DepthStyle(fill: d.of(SurfaceDepth.raised).fill.clear),
                  radius: Radii.control,
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: Space.s12),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      style: context.type.label.copyWith(
                        color: active || s.hovered
                            ? c.foreground
                            : c.foregroundSecondary,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Touch navigation item: icon over label in a 48+ target; the selected
/// item adds a pill behind its icon, so state is not carried by color alone.
class BottomNavItem extends StatelessWidget {
  const BottomNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.foreground : c.foregroundSecondary;
    return Interactive(
      onTap: onTap,
      selected: selected,
      semanticLabel: label,
      builder: (context, s) => ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: ControlHeights.touch + Space.s8,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: Motion.hover,
              width: 56,
              height: 28,
              decoration: BoxDecoration(
                color: selected
                    ? c.selection
                    : s.pressed
                    ? c.statePressed
                    : s.hovered
                    ? c.stateHover
                    : c.stateHover.clear,
                borderRadius: BorderRadius.circular(Radii.full),
              ),
              child: Icon(icon, size: IconSizes.navigation, color: fg),
            ),
            const SizedBox(height: Space.s4),
            Text(
              label,
              style: context.type.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
