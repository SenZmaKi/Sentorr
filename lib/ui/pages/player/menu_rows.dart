import 'package:flutter/material.dart';

import '../../components/interactive.dart';
import '../../components/remote/remote.dart';
import '../../components/scrolling_text.dart';
import '../../components/surface.dart';
import '../../components/toggle.dart';
import '../../shared/theme/theme.dart';

/// The app's floating surface (as menus and preview cards use), so panels
/// over the picture read as part of Sentorr rather than a separate skin.
class PlayerMenuSurface extends StatelessWidget {
  const PlayerMenuSurface({
    super.key,
    required this.child,
    this.width,
    this.padding = const EdgeInsets.all(Space.s8),
  });

  final Widget child;
  final double? width;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DepthBox(
    style: context.depth.of(SurfaceDepth.floating),
    radius: Radii.card,
    border: Border.all(color: context.colors.borderStrong),
    width: width,
    padding: padding,
    child: child,
  );
}

/// One menu row: optional leading glyph, a label, then a value and chevron
/// (navigates) or a check (selected choice).
class PlayerMenuRow extends StatelessWidget {
  const PlayerMenuRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.value,
    this.selected,
    this.chevron = false,
    this.scrollLabel = false,
    this.scrollValue = false,
    bool? initial,
  }) : initial = initial ?? selected ?? false;

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? value;

  /// Non-null on choice rows: whether this is the active choice.
  final bool? selected;
  final bool chevron;
  final bool scrollLabel, scrollValue;

  /// Where a TV remote starts on its page: the active choice, unless said
  /// otherwise.
  final bool initial;

  @override
  Widget build(BuildContext context) =>
      InitialFocus(enabled: initial, child: _row(context));

  Widget _row(BuildContext context) {
    return Interactive(
      onTap: onTap,
      selected: selected,
      borderRadius: Radii.control,
      focusColor: context.colors.focus,
      semanticLabel: value == null ? label : '$label, $value',
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        constraints: BoxConstraints(minHeight: context.density.control),
        padding: const EdgeInsets.symmetric(horizontal: Space.s12),
        decoration: BoxDecoration(
          color: s.pressed
              ? context.colors.statePressed
              : s.hovered
              ? context.colors.stateHover
              : context.colors.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              if (selected != null)
                SizedBox(
                  width: IconSizes.control + Space.s12,
                  child: selected!
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: Icon(
                            Icons.check_rounded,
                            size: IconSizes.control,
                            color: context.colors.foreground,
                          ),
                        )
                      : null,
                )
              else if (icon != null) ...[
                Icon(
                  icon,
                  size: IconSizes.control,
                  color: context.colors.foreground,
                ),
                const SizedBox(width: Space.s12),
              ],
              Expanded(
                child: scrollLabel
                    ? ScrollingText(
                        label,
                        style: context.type.label.copyWith(
                          color: onTap == null
                              ? context.colors.foregroundDisabled
                              : context.colors.foreground,
                        ),
                      )
                    : Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.type.label.copyWith(
                          color: onTap == null
                              ? context.colors.foregroundDisabled
                              : context.colors.foreground,
                        ),
                      ),
              ),
              if (value != null) ...[
                const SizedBox(width: Space.s8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45),
                  child: scrollValue
                      ? ScrollingText(
                          value!,
                          style: context.type.bodySmall.copyWith(
                            color: context.colors.foregroundSecondary,
                          ),
                        )
                      : Text(
                          value!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.type.bodySmall.copyWith(
                            color: context.colors.foregroundSecondary,
                          ),
                        ),
                ),
              ],
              if (chevron)
                Icon(
                  Icons.chevron_right_rounded,
                  size: IconSizes.control,
                  color: context.colors.foregroundSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sub-page header: back to the page it opened from.
class PlayerMenuHeader extends StatelessWidget {
  const PlayerMenuHeader({
    super.key,
    required this.title,
    required this.onBack,
  });

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      InitialFocus(
        child: Interactive(
          onTap: onBack,
          borderRadius: Radii.control,
          focusColor: context.colors.focus,
          semanticLabel: 'Back from $title',
          builder: (context, s) => AnimatedContainer(
            duration: Motion.hover,
            constraints: BoxConstraints(minHeight: context.density.control),
            padding: const EdgeInsets.symmetric(horizontal: Space.s8),
            decoration: BoxDecoration(
              color: s.hovered
                  ? context.colors.stateHover
                  : context.colors.stateHover.clear,
              borderRadius: BorderRadius.circular(Radii.control),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.chevron_left_rounded,
                  size: IconSizes.control,
                  color: context.colors.foreground,
                ),
                const SizedBox(width: Space.s8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(
                      color: context.colors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: Space.s4),
        child: Divider(height: 1),
      ),
    ],
  );
}

/// One menu row that is on or off, pressed anywhere along it.
class PlayerToggleRow extends StatelessWidget {
  const PlayerToggleRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.icon,
    this.initial = false,
  });

  final String label;
  final bool value;

  /// Null when it cannot be changed now.
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  /// Where a TV remote starts on its page.
  final bool initial;

  @override
  Widget build(BuildContext context) => InitialFocus(
    enabled: initial,
    child: Semantics(
      toggled: value,
      child: Interactive(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        borderRadius: Radii.control,
        focusColor: context.colors.focus,
        semanticLabel: label,
        builder: (context, s) => AnimatedContainer(
          duration: Motion.hover,
          constraints: BoxConstraints(minHeight: context.density.control),
          padding: const EdgeInsets.symmetric(horizontal: Space.s12),
          decoration: BoxDecoration(
            color: s.pressed
                ? context.colors.statePressed
                : s.hovered
                ? context.colors.stateHover
                : context.colors.stateHover.clear,
            borderRadius: BorderRadius.circular(Radii.control),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: IconSizes.control,
                  color: context.colors.foreground,
                ),
                const SizedBox(width: Space.s12),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.label.copyWith(
                    color: context.colors.foreground,
                  ),
                ),
              ),
              const SizedBox(width: Space.s8),
              // The row is the control; this shows its state.
              ExcludeSemantics(
                child: ExcludeFocus(
                  child: IgnorePointer(
                    child: SToggle(
                      value: value,
                      onChanged: onChanged,
                      semanticLabel: label,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Names a group of rows within a page.
class PlayerMenuHeading extends StatelessWidget {
  const PlayerMenuHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Space.s12,
      Space.s12,
      Space.s12,
      Space.s4,
    ),
    child: Text(label, style: context.type.label),
  );
}

/// A sentence among the rows, explaining them or saying what happened.
class PlayerMenuNote extends StatelessWidget {
  const PlayerMenuNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Space.s12),
    child: Text(
      text,
      style: context.type.bodySmall.copyWith(
        color: context.colors.foregroundSecondary,
      ),
    ),
  );
}
