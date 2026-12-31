import 'package:flutter/material.dart';

import '../../components/buttons.dart';
import '../../components/interactive.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';

/// A setting moved a step at a time. Pressing the amount resets it. Used
/// rather than a slider so a TV remote can still pass over the row.
class PlayerStepRow extends StatelessWidget {
  const PlayerStepRow({
    super.key,
    required this.label,
    required this.value,
    required this.lessTooltip,
    required this.moreTooltip,
    required this.onLess,
    required this.onMore,
    required this.onReset,
    this.initial = false,
  });

  final String label, value, lessTooltip, moreTooltip;

  /// Null at the end of its range.
  final VoidCallback? onLess, onMore;

  /// Null when there is nothing to reset.
  final VoidCallback? onReset;

  /// Whether a TV remote starts on the amount.
  final bool initial;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: Space.s12),
    child: Row(
      children: [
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
        SIconButton(
          icon: Icons.remove_rounded,
          tooltip: lessTooltip,
          onPressed: onLess,
        ),
        Tooltip(
          message: 'Reset',
          child: InitialFocus(
            enabled: initial,
            child: _Amount(value, onReset: onReset),
          ),
        ),
        SIconButton(
          icon: Icons.add_rounded,
          tooltip: moreTooltip,
          onPressed: onMore,
        ),
      ],
    ),
  );
}

/// The current value: as readable at its default, where there is nothing to
/// reset, and as wide in every row so that the buttons line up.
class _Amount extends StatelessWidget {
  const _Amount(this.value, {required this.onReset});

  final String value;
  final VoidCallback? onReset;

  static const _minWidth = 72.0;

  @override
  Widget build(BuildContext context) => Interactive(
    onTap: onReset,
    borderRadius: Radii.control,
    focusColor: context.colors.focus,
    semanticLabel: value,
    builder: (context, s) => AnimatedContainer(
      duration: Motion.hover,
      constraints: BoxConstraints(
        minWidth: _minWidth,
        minHeight: context.density.control,
      ),
      padding: const EdgeInsets.symmetric(horizontal: Space.s8),
      decoration: BoxDecoration(
        color: s.pressed
            ? context.colors.statePressed
            : s.hovered
            ? context.colors.stateHover
            : context.colors.stateHover.clear,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          value,
          maxLines: 1,
          style: context.type.label.copyWith(
            color: onReset == null
                ? context.colors.foregroundSecondary
                : context.colors.foreground,
          ),
        ),
      ),
    ),
  );
}
