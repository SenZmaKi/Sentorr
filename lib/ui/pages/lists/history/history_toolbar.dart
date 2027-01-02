import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../components/buttons.dart';
import '../../../components/chips.dart';
import '../../../components/remote/remote.dart';
import '../../../components/selection/selection_item.dart';
import '../../../shared/theme/theme.dart';
import '../list_filter.dart';
import '../list_panes.dart';
import 'history_filter.dart';
import 'history_format.dart';
import 'history_removal.dart';

/// What the history below is narrowed to, each choice offered only where it
/// would leave something out; then selecting and clearing.
class HistoryToolbar extends ConsumerWidget {
  const HistoryToolbar({super.key, required this.entries});

  /// The whole history.
  final List<WatchEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(historyFilterProvider);
    final change = ref.read(historyFilterProvider.notifier);
    bool divides(bool Function(WatchEntry) test) =>
        entries.any(test) && !entries.every(test);
    return FocusGroup(
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (filter.span case final span?)
                  SChip(
                    label: spanLabel(span),
                    selected: true,
                    removable: true,
                    onTap: () {
                      change.narrow(null);
                      // The chip goes with it.
                      ListPanes.toTitles(context);
                    },
                  ),
                if (filter.kind != ListKind.all || divides((e) => e.isEpisode))
                  for (final kind in const [ListKind.movies, ListKind.series])
                    SChip(
                      label: kind.label,
                      selected: filter.kind == kind,
                      onTap: () => change.toggleKind(kind),
                    ),
                if (filter.unfinished || divides((e) => e.seen))
                  SChip(
                    label: 'Left partway',
                    selected: filter.unfinished,
                    onTap: change.toggleUnfinished,
                  ),
              ],
            ),
          ),
          const SelectButton(),
          SIconButton(
            icon: Icons.delete_sweep_outlined,
            tooltip: 'Clear all history',
            onPressed: () => clearHistory(context),
          ),
        ],
      ),
    );
  }
}
