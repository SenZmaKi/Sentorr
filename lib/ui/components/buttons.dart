import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'interactive.dart';
import 'surface.dart';

enum ButtonVariant { primary, secondary, ghost, destructive }

class SButton extends StatelessWidget {
  const SButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = ButtonVariant.secondary,
    this.icon,
    this.leading,
    this.loading = false,
    this.labelContent,
    this.progress,
    this.autofocus = false,
    this.focusNode,
  });

  const SButton.primary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.labelContent,
    this.progress,
    this.autofocus = false,
    this.focusNode,
  }) : variant = ButtonVariant.primary,
       leading = null;

  const SButton.ghost({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.labelContent,
    this.progress,
    this.autofocus = false,
    this.focusNode,
  }) : variant = ButtonVariant.ghost,
       leading = null;

  const SButton.destructive({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
    this.labelContent,
    this.progress,
    this.autofocus = false,
    this.focusNode,
  }) : variant = ButtonVariant.destructive,
       leading = null;

  final String label;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final IconData? icon;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Drawn in place of [icon], e.g. a progress ring; sized as an icon.
  final Widget? leading;
  final bool loading;

  /// Drawn in place of the [label] text, e.g. a label with a skeleton
  /// slot; [label] stays the accessible name.
  final Widget? labelContent;

  /// Fills the button from its start edge, 0–1, e.g. a countdown to an
  /// automatic action; null draws no fill.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final raised = context.depth.of(SurfaceDepth.raised);
    final remote = context.input == InputMode.remote;
    return Interactive(
      // Loading keeps the context but blocks duplicate activation.
      onTap: loading ? null : onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      paintFocusHighlight: variant != ButtonVariant.primary,
      semanticLabel: loading ? '$label, busy' : label,
      builder: (context, s) {
        final disabled = !s.enabled && !loading;
        late DepthStyle style;
        late Color fg;
        BoxBorder? border;
        switch (variant) {
          case ButtonVariant.primary:
            final fill = s.pressed
                ? c.actionPressed
                : s.hovered || s.focused
                ? c.action
                : remote
                ? c.action.withValues(alpha: 0.78)
                : c.action;
            style = DepthStyle(
              fill: fill,
              shadows: s.pressed
                  ? raised.shadows.take(1).toList()
                  : raised.shadows,
            );
            fg = c.onAction;
            if (s.focused) {
              border = Border.all(
                color: c.onAction.withValues(alpha: s.pressed ? 0.55 : 0.35),
                width: 1.5,
              );
            }
          case ButtonVariant.secondary:
            style = s.pressed
                ? raised.pressed(c.statePressed)
                : s.hovered
                ? raised.hovered()
                : raised;
            fg = c.foreground;
            border = Border.all(color: c.borderStrong);
          case ButtonVariant.ghost:
            style = DepthStyle(
              fill: s.pressed
                  ? c.statePressed
                  : s.hovered
                  ? c.stateHover
                  : c.stateHover.clear,
            );
            fg = c.foreground;
          case ButtonVariant.destructive:
            style = DepthStyle(
              fill: s.pressed || s.hovered
                  ? c.errorSurface
                  : c.errorSurface.clear,
            );
            fg = c.error;
            border = Border.all(color: c.error);
        }
        if (disabled) {
          style = DepthStyle(fill: c.surfaceInset);
          fg = c.foregroundDisabled;
          border = null;
        }
        final box = DepthBox(
          style: style,
          radius: Radii.control,
          border: border,
          minHeight: context.density.control,
          padding: const EdgeInsets.symmetric(horizontal: Space.s16),
          // Centred when a layout stretches the button, e.g. a phone hero.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (loading)
                SizedBox.square(
                  dimension: IconSizes.metadata,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                )
              else if (leading != null)
                SizedBox.square(dimension: IconSizes.control, child: leading)
              else if (icon != null)
                Icon(icon, size: IconSizes.control, color: fg),
              if (loading || icon != null || leading != null)
                const SizedBox(width: Space.s8),
              // Wraps rather than overflows in a narrow sheet at large text.
              Flexible(
                child: labelContent != null
                    ? DefaultTextStyle(
                        style: context.type.label.copyWith(color: fg),
                        child: ExcludeSemantics(child: labelContent!),
                      )
                    : Text(
                        label,
                        textAlign: TextAlign.center,
                        style: context.type.label.copyWith(color: fg),
                      ),
              ),
            ],
          ),
        );
        final progress = this.progress;
        if (progress == null) return box;
        return Stack(
          children: [
            box,
            Positioned.fill(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.control),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: progress.clamp(0, 1),
                      heightFactor: 1,
                      child: ColoredBox(color: fg.withValues(alpha: 0.18)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Ghost icon button with an accessible label and tooltip.
class SIconButton extends StatelessWidget {
  const SIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.selected = false,
    this.glyph,
  });

  final IconData icon;

  /// Drawn in place of [icon], e.g. a progress ring; sized as an icon.
  final Widget? glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final label = shortcutLabel(context, tooltip);
    return Tooltip(
      message: label,
      child: Interactive(
        onTap: onPressed,
        semanticLabel: label,
        selected: selected,
        builder: (context, s) => SizedBox.square(
          dimension: context.density.iconButton,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.hover,
              width: context.density.iconFace,
              height: context.density.iconFace,
              decoration: BoxDecoration(
                color: s.pressed
                    ? c.statePressed
                    : s.hovered
                    ? c.stateHover
                    : selected
                    ? c.selection
                    : c.stateHover.clear,
                borderRadius: BorderRadius.circular(Radii.control),
              ),
              child: Center(
                child:
                    glyph ??
                    Icon(
                      icon,
                      size: IconSizes.control,
                      color: s.enabled ? c.foreground : c.foregroundDisabled,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
