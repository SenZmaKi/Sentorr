import 'package:flutter/material.dart';

import '../../components/buttons.dart';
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
            child: SButton.ghost(label: value, onPressed: onReset),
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
