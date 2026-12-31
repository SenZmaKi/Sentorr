import 'package:flutter/widgets.dart';

import '../../../player/track_delay.dart';
import 'step_row.dart';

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
  Widget build(BuildContext context) => PlayerStepRow(
    label: label,
    value: amount(value),
    lessTooltip: '$label: 0.1 s earlier',
    moreTooltip: '$label: 0.1 s later',
    onLess: () => onChanged(value - TrackDelay.step),
    onMore: () => onChanged(value + TrackDelay.step),
    onReset: value == Duration.zero ? null : () => onChanged(Duration.zero),
  );
}
