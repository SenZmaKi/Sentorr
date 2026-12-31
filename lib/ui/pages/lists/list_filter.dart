import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/notifier.dart';
import '../../../imdb/models.dart';
import '../../../lists/models.dart';
import '../../../watching/notifier.dart';
import '../../components/buttons.dart';
import '../../components/inputs.dart';
import '../../components/select.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'list_panes.dart';
import 'list_sections.dart';

/// How a list is ordered.
enum ListSort {
  changed('Recently moved'),
  watched('Recently watched'),
  title('Title'),
  year('Newest first');

  const ListSort(this.label);
  final String label;
}

/// Which kind of title a list shows.
enum ListKind {
  all('Movies and series'),
  movies('Movies'),
  series('Series');

  const ListKind(this.label);
  final String label;

  bool accepts(ImdbTitle t) => switch (this) {
    all => true,
    movies => t.canHaveEpisodes != true,
    series => t.canHaveEpisodes == true,
  };
}

/// What the viewer narrowed the Lists page to. The words go when another
/// section is picked; the order and kind stay.
class ListFilter {
  const ListFilter({
    this.words = '',
    this.sort = ListSort.changed,
    this.kind = ListKind.all,
  });

  final String words;
  final ListSort sort;
  final ListKind kind;

  bool get narrows => words.trim().isNotEmpty || kind != ListKind.all;

  /// Whether every word typed is in [title].
  bool matches(String title) {
    final name = title.toLowerCase();
    return words.toLowerCase().split(' ').every(name.contains);
  }

  /// [entries], newest change first, narrowed and put in order.
  List<ListEntry> apply(
    List<ListEntry> entries,
    Map<String, DateTime> lastWatched,
  ) {
    final kept = [
      for (final e in entries)
        if (kind.accepts(e.title) && matches(e.title.title)) e,
    ];
    final never = DateTime(0);
    return switch (sort) {
      ListSort.changed => kept,
      ListSort.watched =>
        kept..sort(
          (a, b) => (lastWatched[b.id] ?? never).compareTo(
            lastWatched[a.id] ?? never,
          ),
        ),
      ListSort.title =>
        kept..sort(
          (a, b) => a.title.title.toLowerCase().compareTo(
            b.title.title.toLowerCase(),
          ),
        ),
      ListSort.year =>
        kept..sort(
          (a, b) =>
              (b.title.releaseYear ?? 0).compareTo(a.title.releaseYear ?? 0),
        ),
    };
  }
}

final listFilterProvider = NotifierProvider<ListFilterNotifier, ListFilter>(
  ListFilterNotifier.new,
);

class ListFilterNotifier extends Notifier<ListFilter> {
  @override
  ListFilter build() {
    ref.listen(listsSectionProvider, (_, _) => change(words: ''));
    return const ListFilter();
  }

  void change({String? words, ListSort? sort, ListKind? kind}) =>
      state = ListFilter(
        words: words ?? state.words,
        sort: sort ?? state.sort,
        kind: kind ?? state.kind,
      );
}

/// When the viewer last played or marked each movie or series, by id. A
/// series' own record only keeps when its furthest episode was reached.
final lastWatchedProvider = Provider<Map<String, DateTime>>((ref) {
  final latest = <String, DateTime>{};
  void note(String id, DateTime at) {
    if (latest[id]?.isAfter(at) != true) latest[id] = at;
  }

  for (final e in ref.watch(watchHistoryProvider)) {
    note(e.key, e.updatedAt);
  }
  for (final s in ref.watch(followedSeriesProvider)) {
    if (!s.manual) note(s.id, s.watchedAt);
  }
  return latest;
});

/// Finds, narrows and orders the titles below it. [arrange] is off where
/// only finding by name applies.
class ListFilterBar extends ConsumerStatefulWidget {
  const ListFilterBar({super.key, this.arrange = true});

  final bool arrange;

  /// Shorter lists are scanned faster than searched.
  static const worthwhile = 10;

  @override
  ConsumerState<ListFilterBar> createState() => _ListFilterBarState();
}

class _ListFilterBarState extends ConsumerState<ListFilterBar> {
  late final _words = TextEditingController(
    text: ref.read(listFilterProvider).words,
  );

  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(listFilterProvider);
    final change = ref.read(listFilterProvider.notifier).change;
    ref.listen(listFilterProvider.select((f) => f.words), (_, words) {
      if (_words.text != words) _words.text = words;
    });
    final find = STextField(
      controller: _words,
      focusNode: _focus,
      onSubmitted: (_) => ListPanes.toTitles(context),
      hint: 'Find a title',
      semanticLabel: 'Find a title in this list',
      prefixIcon: Icons.search_rounded,
      onChanged: (words) => change(words: words),
      trailing: filter.words.isEmpty
          ? null
          : SIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Clear',
              onPressed: () {
                // This button goes with the words.
                if (context.input == InputMode.remote) _focus.requestFocus();
                change(words: '');
              },
            ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s24),
      child: !widget.arrange
          ? find
          : LayoutBuilder(
              builder: (context, box) {
                final choices = [
                  Expanded(
                    child: SSelect(
                      options: ListKind.values,
                      selected: {filter.kind},
                      labelOf: (k) => k.label,
                      onSelected: (k) => change(kind: k),
                      semanticLabel: 'Show',
                    ),
                  ),
                  const SizedBox(width: Space.s8),
                  Expanded(
                    child: SSelect(
                      options: ListSort.values,
                      selected: {filter.sort},
                      labelOf: (s) => s.label,
                      onSelected: (s) => change(sort: s),
                      semanticLabel: 'Order',
                      icon: Icons.sort_rounded,
                    ),
                  ),
                ];
                return box.maxWidth < 560
                    ? Column(
                        spacing: Space.s8,
                        children: [
                          find,
                          Row(children: choices),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: find),
                          const SizedBox(width: Space.s8),
                          Expanded(child: Row(children: choices)),
                        ],
                      );
              },
            ),
    );
  }
}

/// In place of a list when the filter leaves nothing of it.
class NoListMatches extends ConsumerWidget {
  const NoListMatches({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: Space.s32),
    child: Column(
      spacing: Space.s12,
      children: [
        Text(
          'Nothing here matches',
          textAlign: TextAlign.center,
          style: context.type.subtitle.copyWith(
            color: context.colors.foreground,
          ),
        ),
        SButton.ghost(
          label: 'Show all',
          onPressed: () {
            ref
                .read(listFilterProvider.notifier)
                .change(words: '', kind: ListKind.all);
            ListPanes.toTitles(context);
          },
        ),
      ],
    ),
  );
}
