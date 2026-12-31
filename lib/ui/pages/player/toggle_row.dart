import 'package:flutter/material.dart';

import '../../components/interactive.dart';
import '../../components/remote/remote.dart';
import '../../components/toggle.dart';
import '../../shared/theme/theme.dart';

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
