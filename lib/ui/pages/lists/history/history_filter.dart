import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../list_filter.dart';

/// What the viewer narrowed their history to, besides the words in
/// [listFilterProvider]. [span] is picked on the strip, which shows the rest.
class HistoryFilter {
  const HistoryFilter({
    this.kind = ListKind.all,
    this.unfinished = false,
    this.span,
  });

  final ListKind kind;
  final bool unfinished;
  final HistorySpan? span;

  bool accepts(WatchEntry e) =>
      kind.accepts(e.show) && (!unfinished || !e.seen);

  HistoryFilter copyWith({ListKind? kind, bool? unfinished}) => HistoryFilter(
    kind: kind ?? this.kind,
    unfinished: unfinished ?? this.unfinished,
    span: span,
  );
}

/// Forgotten once the viewer leaves the section.
final historyFilterProvider =
    NotifierProvider.autoDispose<HistoryFilterNotifier, HistoryFilter>(
      HistoryFilterNotifier.new,
    );

class HistoryFilterNotifier extends Notifier<HistoryFilter> {
  @override
  HistoryFilter build() => const HistoryFilter();

  /// Shows only [kind], or everything again.
  void toggleKind(ListKind kind) =>
      state = state.copyWith(kind: state.kind == kind ? ListKind.all : kind);

  void toggleUnfinished() =>
      state = state.copyWith(unfinished: !state.unfinished);

  /// Shows only [span]; null for all of it.
  void narrow(HistorySpan? span) => state = HistoryFilter(
    kind: state.kind,
    unfinished: state.unfinished,
    span: span,
  );

  void reset() => state = const HistoryFilter();
}
