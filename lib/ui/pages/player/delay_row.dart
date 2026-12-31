import 'package:flutter/widgets.dart';

import '../../../player/track_delay.dart';
import 'menu_rows.dart';
import 'step_row.dart';

/// Moves a track earlier or later in tenths of a second. Pressing the
/// amount puts it back in step with the file. Once moved, it says how long
/// that lasts.
class DelayRow extends StatelessWidget {
  const DelayRow({
    super.key,
    required this.label,
    required this.value,
    required this.remembered,
    required this.onChanged,
  });

  final String label;
  final Duration value;

  /// Whether it comes back the next time the file plays.
  final bool remembered;
  final ValueChanged<Duration> onChanged;

  static String amount(Duration value) {
    final seconds = (value.inMilliseconds.abs() / 1000).toStringAsFixed(1);
    return value == Duration.zero
        ? '0.0 s'
        : '${value.isNegative ? '−' : '+'}$seconds s';
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _row(),
      if (value != Duration.zero)
        PlayerMenuNote(
          remembered
              ? 'Remembered for this file.'
              : 'Lasts until another video opens.',
        ),
    ],
  );

  Widget _row() => PlayerStepRow(
    label: label,
    value: amount(value),
    lessTooltip: '$label: 0.1 s earlier',
    moreTooltip: '$label: 0.1 s later',
    onLess: () => onChanged(value - TrackDelay.step),
    onMore: () => onChanged(value + TrackDelay.step),
    onReset: value == Duration.zero ? null : () => onChanged(Duration.zero),
  );
}
