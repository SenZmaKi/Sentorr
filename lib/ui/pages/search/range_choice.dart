import 'package:flutter/material.dart';

import '../../../search/models.dart';
import '../../components/range_field.dart' show formatBound;
import '../../components/select.dart';
import '../../shared/theme/theme.dart';

/// A minimum and maximum picked from lists, where typing numbers is a chore:
/// `RangeField` for a TV remote. Neither offers what would turn the range
/// around.
class RangeChoice<T extends num> extends StatelessWidget {
  const RangeChoice({
    super.key,
    required this.name,
    required this.value,
    required this.minimums,
    required this.maximums,
    required this.onChanged,
  });

  /// Lower-case filter name for accessible labels, e.g. "year".
  final String name;
  final Bounds<T> value;

  /// In the order they are listed.
  final List<T> minimums, maximums;
  final ValueChanged<Bounds<T>> onChanged;

  /// [choices] with [current], which may have been typed elsewhere.
  static List<T> _with<T extends num>(List<T> choices, T? current) {
    if (current == null || choices.contains(current)) return choices;
    final up = choices.first < choices.last;
    return [...choices, current]
      ..sort((a, b) => up ? a.compareTo(b) : b.compareTo(a));
  }

  @override
  Widget build(BuildContext context) {
    final Bounds(:min, :max) = value;
    Widget side(
      String side,
      T? current,
      Iterable<T> options,
      void Function(T? v) pick,
    ) => Expanded(
      child: SSelect<T>(
        options: options.toList(),
        selected: {?current},
        labelOf: formatBound,
        semanticLabel: '$side $name',
        onSelected: pick,
        onClear: () => pick(null),
      ),
    );
    return Row(
      children: [
        side(
          'Minimum',
          min,
          _with(minimums, min).where((v) => max == null || v <= max),
          (v) => onChanged(Bounds(min: v, max: max)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s8),
          child: Text(
            'to',
            style: context.type.bodySmall.copyWith(
              color: context.colors.foregroundMuted,
            ),
          ),
        ),
        side(
          'Maximum',
          max,
          _with(maximums, max).where((v) => min == null || v >= min),
          (v) => onChanged(Bounds(min: min, max: v)),
        ),
      ],
    );
  }
}

const ratingChoices = [9.0, 8.5, 8.0, 7.5, 7.0, 6.5, 6.0, 5.0, 4.0, 3.0, 2.0];
const runtimeChoices = [15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 240];

/// The last few years, then whole decades: their first years, or with
/// [ends] their last.
List<int> yearChoices({bool ends = false}) {
  final now = DateTime.now().year;
  return [
    for (var y = now; y > now - 5; y--) y,
    for (var d = now ~/ 10 * 10; d >= 1920; d -= 10)
      if (d + (ends ? 9 : 0) <= now - 5) d + (ends ? 9 : 0),
  ];
}
