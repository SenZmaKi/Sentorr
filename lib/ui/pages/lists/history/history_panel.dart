import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../../watching/notifier.dart';
import '../../../components/buttons.dart';
import '../../../components/motion.dart';
import '../../../components/remote/remote.dart';
import '../../../components/selection/selection.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../browse_titles.dart';
import '../list_filter.dart';
import '../list_panes.dart';
import 'history_filter.dart';
import 'history_removal.dart';
import 'history_row.dart';
import 'history_strip.dart';
import 'history_thread.dart';
import 'history_toolbar.dart';

/// Everything the viewer has watched: a strip of it all over time, then each
/// day's movies and episodes down a thread, newest first. A sliver that
/// builds only the rows near the screen.
class HistoryPanel extends ConsumerStatefulWidget {
  const HistoryPanel({super.key});

  @override
  ConsumerState<HistoryPanel> createState() => _HistoryPanelState();
}

/// One row of the list: a movie, an episode or a run of them.
class _Line {
  _Line(this.id, this.entries, {this.day, this.nested = false, this.run});

  final String id;
  final List<WatchEntry> entries;

  /// Set on the first row of a day.
  final HistoryDay? day;
  final bool nested;

  /// Set when the row folds.
  final HistoryRun? run;
}

class _HistoryPanelState extends ConsumerState<HistoryPanel> {
  /// Runs showing their episodes, by id.
  final _unfolded = <String>{};

  List<_Line> _lines(List<WatchEntry> entries) => [
    for (final day in historyDays(entries))
      for (final (i, run) in day.runs.indexed) ...[
        _Line(
          run.single ? run.latest.viewingKey : run.id,
          run.entries,
          day: i == 0 ? day : null,
          run: run.single ? null : run,
        ),
        if (!run.single && _unfolded.contains(run.id))
          for (final e in run.entries) _Line(e.viewingKey, [e], nested: true),
      ],
  ];

  @override
  Widget build(BuildContext context) {
    final all = [
      for (final e in ref.watch(watchHistoryProvider)) ...e.viewings,
    ];
    if (all.isEmpty) return const SliverToBoxAdapter(child: _Empty());
    final words = ref.watch(listFilterProvider);
    final filter = ref.watch(historyFilterProvider);
    final found = [
      for (final e in all)
        if (filter.accepts(e) &&
            words.matches('${e.show.title} ${e.title.title}'))
          e,
    ];
    final span = filter.span;
    final lines = _lines([
      for (final e in found)
        if (span == null || span.holds(e.updatedAt)) e,
    ]);
    // An unfolded run is selected by its episodes.
    bool selectable(_Line l) => l.run == null || !_unfolded.contains(l.run!.id);
    final held = {
      for (final l in lines)
        if (selectable(l)) l.id: l.entries,
    };
    return SelectionSource(
      group: 'history',
      ids: [...held.keys],
      actions: (_, ids) {
        final picked = [for (final id in ids) ...?held[id]];
        return [
          SelectionAction(
            picked.length == ids.length
                ? 'Remove'
                : 'Remove ${picked.length} entries',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            run: (context) => removeFromHistory(context, picked),
          ),
        ];
      },
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (found.isNotEmpty) ...[
                  HistoryStrip(
                    entries: found,
                    span: span,
                    onPick: ref.read(historyFilterProvider.notifier).narrow,
                  ),
                  const SizedBox(height: Space.s24),
                ],
                if (all.length >= ListFilterBar.worthwhile ||
                    words.words.isNotEmpty)
                  const ListFilterBar(arrange: false),
                HistoryToolbar(entries: all),
                const SizedBox(height: Space.s16),
              ],
            ),
          ),
          if (lines.isEmpty)
            const SliverToBoxAdapter(child: _NoMatches())
          else
            SliverLayoutBuilder(
              builder: (context, box) =>
                  _list(lines, selectable, compact: box.crossAxisExtent < 560),
            ),
        ],
      ),
    );
  }

  Widget _list(
    List<_Line> lines,
    bool Function(_Line) selectable, {
    required bool compact,
  }) {
    final places = {for (final (i, l) in lines.indexed) l.id: i};
    return FocusGroup.column(
      itemCount: lines.length,
      child: SliverList.builder(
        itemCount: lines.length,
        findChildIndexCallback: (key) =>
            key is ValueKey ? places[key.value] : null,
        itemBuilder: (context, i) {
          final line = lines[i];
          final run = line.run;
          return FocusItem(
            key: ValueKey(line.id),
            index: i,
            id: line.id,
            child: _Threaded(
              day: line.day,
              first: i == 0,
              last: i == lines.length - 1,
              seen: line.entries.every((e) => e.seen),
              nested: line.nested,
              compact: compact,
              child: HistoryRow(
                entries: line.entries,
                nested: line.nested,
                unfolded: run != null && _unfolded.contains(run.id),
                onToggle: run == null
                    ? null
                    : () => setState(
                        () => _unfolded.remove(run.id)
                            ? null
                            : _unfolded.add(run.id),
                      ),
                selectionId: selectable(line) ? line.id : null,
                compact: compact,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A row on the thread, the day beside the first of it, or above it where
/// there is no room beside.
class _Threaded extends StatelessWidget {
  const _Threaded({
    required this.day,
    required this.first,
    required this.last,
    required this.seen,
    required this.nested,
    required this.compact,
    required this.child,
  });

  final HistoryDay? day;
  final bool first, last, seen, nested, compact;
  final Widget child;

  static const _dayWidth = 104.0;

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final row = Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: -historyThreadWidth,
          top: 0,
          bottom: 0,
          width: historyThreadWidth,
          child: HistoryKnot(seen: seen, small: nested),
        ),
      ],
    );
    final side = compact ? 0.0 : _dayWidth;
    final gap = day == null || first ? 0.0 : Space.s16;
    return Stack(
      children: [
        Positioned(
          left: side,
          top: 0,
          bottom: 0,
          width: historyThreadWidth,
          child: HistoryThread(last: last),
        ),
        Padding(
          padding: EdgeInsets.only(top: gap),
          child: compact
              ? Padding(
                  padding: const EdgeInsets.only(left: historyThreadWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (day != null)
                        Padding(
                          padding: const EdgeInsets.all(Space.s8),
                          child: _DayLabel(day, inline: true),
                        ),
                      row,
                    ],
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: _dayWidth,
                      child: day == null
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(top: Space.s12),
                              child: _DayLabel(day),
                            ),
                    ),
                    const SizedBox(width: historyThreadWidth),
                    Expanded(child: row),
                  ],
                ),
        ),
      ],
    );
  }
}

/// A day and how much was watched in it.
class _DayLabel extends StatelessWidget {
  const _DayLabel(this.day, {this.inline = false});

  final HistoryDay day;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = Text(
      relativeDay(day.day),
      style: context.type.label.copyWith(
        color: c.foreground,
        fontWeight: FontWeight.w600,
      ),
    );
    final total = Text(
      stampLabel(day.watched),
      style: context.type.technical.copyWith(color: c.foregroundMuted),
    );
    return Semantics(
      header: true,
      child: inline
          ? Wrap(
              spacing: Space.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [name, total],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, total],
            ),
    );
  }
}

class _NoMatches extends ConsumerWidget {
  const _NoMatches();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: Space.s32),
    child: Column(
      spacing: Space.s12,
      children: [
        Text(
          'Nothing you watched matches',
          textAlign: TextAlign.center,
          style: context.type.subtitle.copyWith(
            color: context.colors.foreground,
          ),
        ),
        SButton.ghost(
          label: 'Show all',
          onPressed: () {
            ref.read(listFilterProvider.notifier).change(words: '');
            ref.read(historyFilterProvider.notifier).reset();
            ListPanes.toTitles(context);
          },
        ),
      ],
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s64),
      child: Reveal(
        child: Column(
          children: [
            Icon(Icons.history_rounded, size: 40, color: c.foregroundMuted),
            const SizedBox(height: Space.s12),
            Text(
              'Nothing watched yet',
              textAlign: TextAlign.center,
              style: context.type.subtitle.copyWith(color: c.foreground),
            ),
            const SizedBox(height: Space.s4),
            Text(
              'Movies and episodes you play show up here, by day.',
              textAlign: TextAlign.center,
              style: context.type.bodySmall.copyWith(
                color: c.foregroundSecondary,
              ),
            ),
            const BrowseTitles(),
          ],
        ),
      ),
    );
  }
}
