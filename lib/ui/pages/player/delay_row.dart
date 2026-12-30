import 'package:flutter/material.dart';

import '../../../player/track_delay.dart';
import '../../components/buttons.dart';
import '../../shared/theme/theme.dart';

/// Moves a track earlier or later in tenths of a second. Pressing the
/// amount puts it back in step with the file.
class DelayRow extends StatelessWidget {
  const DelayRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Duration value;
  final ValueChanged<Duration> onChanged;

  static String amount(Duration value) {
    final seconds = (value.inMilliseconds.abs() / 1000).toStringAsFixed(1);
    return value == Duration.zero
        ? '0.0 s'
        : '${value.isNegative ? '−' : '+'}$seconds s';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: Space.s12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.label.copyWith(
              color: context.colors.foreground,
            ),
          ),
        ),
        SIconButton(
          icon: Icons.remove_rounded,
          tooltip: '$label: 0.1 s earlier',
          onPressed: () => onChanged(value - TrackDelay.step),
        ),
        Tooltip(
          message: 'Reset',
          child: SButton.ghost(
            label: amount(value),
            onPressed: value == Duration.zero
                ? null
                : () => onChanged(Duration.zero),
          ),
        ),
        SIconButton(
          icon: Icons.add_rounded,
          tooltip: '$label: 0.1 s later',
          onPressed: () => onChanged(value + TrackDelay.step),
        ),
      ],
    ),
  );
}
