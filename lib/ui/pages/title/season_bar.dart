import 'package:flutter/material.dart';

import '../../components/chips.dart';
import '../../components/remote/remote.dart';
import '../../components/select.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';

/// Picks a series' season, with what can be done to the whole of it beside:
/// chips, or for a TV remote a menu, so the actions and the episodes stay a
/// press away however many seasons there are.
class SeasonBar extends StatelessWidget {
  const SeasonBar({
    super.key,
    required this.seasons,
    required this.season,
    required this.onPick,
    this.actions,
  });

  final List<int> seasons;
  final int season;
  final ValueChanged<int> onPick;
  final Widget? actions;

  @override
  Widget build(BuildContext context) =>
      context.input == InputMode.remote ? _remote() : _chips();

  Widget _remote() {
    final items = [
      if (seasons.length > 1)
        SizedBox(
          width: 176,
          child: SSelect<int>(
            options: seasons,
            selected: {season},
            labelOf: seasonLabel,
            onSelected: onPick,
            semanticLabel: 'Season',
          ),
        ),
      ?actions,
    ];
    return FocusGroup.row(
      itemCount: items.length,
      entry: 0,
      child: Row(
        spacing: Space.s12,
        children: [
          for (final (i, item) in items.indexed)
            FocusItem(
              index: i,
              id: item == actions ? 'actions' : 'season',
              child: item,
            ),
        ],
      ),
    );
  }

  // The season's download sits at the end of its chips, beside the column
  // of episode downloads below.
  Widget _chips() => Row(
    children: [
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // Room for the chips' outset focus rings.
          padding: const EdgeInsets.all(Space.s4),
          child: Row(
            spacing: Space.s8,
            children: [
              for (final n in seasons)
                SChip(
                  label: seasonLabel(n),
                  selected: n == season,
                  onTap: () => onPick(n),
                ),
            ],
          ),
        ),
      ),
      if (actions case final actions?) ...[
        const SizedBox(width: Space.s8),
        // Lines up with the episode rows' download buttons.
        Padding(
          padding: const EdgeInsets.only(right: Space.s12),
          child: actions,
        ),
      ],
    ],
  );
}
