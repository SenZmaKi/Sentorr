import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../search/models.dart' show SearchQuery;
import '../../../search/notifier.dart';
import '../../../search/recent.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/card_skeleton.dart';
import '../../components/cards/poster_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/grid_cascade.dart';
import '../../components/load_error.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import '../../shared/play_route.dart';
import 'search_remote.dart';

/// Poster grid of results: skeletons while the first search loads, the last
/// results dimmed while a new one does, more skeletons while the next page loads, and plain-language empty and
/// failure states in the same rhythm.
/// Posters ripple in diagonally as results arrive, as the grid scrolls to
/// them and as each further page loads; a new search plays it afresh.
class SearchResults extends ConsumerStatefulWidget {
  const SearchResults({super.key, required this.remote});

  final SearchRemote remote;

  @override
  ConsumerState<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends ConsumerState<SearchResults> {
  final _cascade = GridCascade({});

  // Nominal tile width by the grid's own width class (DESIGN: 160–220);
  // columns grow from it to fill the row.
  static double _tileWidth(double width) =>
      LayoutSize(Size(width, 0))
          .pick(compact: 176.0, medium: 160.0, expanded: 176.0, large: 200.0);
  static const _gap = Space.s16;

  /// A search worth offering again is one that led somewhere.
  void _follow(void Function() open) {
    ref
        .read(recentSearchesProvider.notifier)
        .add(ref.read(searchProvider).query.term);
    open();
  }

  /// What was pressed goes as the search runs again.
  void _again() {
    if (context.input == InputMode.remote) widget.remote.awaitResults();
  }

  Widget _poster(ImdbTitle title) => titlePoster(
    title,
    onOpen: () => _follow(() => ref.openTitle(title)),
    onPlay: () => _follow(() => ref.playOrPickUp(title)),
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(searchProvider.select((s) => s.results.loading), (_, loading) {
      if (!loading) _cascade.played.clear();
    });
    final r = ref.watch(searchProvider.select((s) => s.results));
    final search = ref.read(searchProvider.notifier);
    if (!r.loading && r.items.isEmpty) {
      return SliverToBoxAdapter(
        child: r.error != null
            ? Padding(
                padding: const EdgeInsets.only(top: Space.s24),
                child: LoadError(
                  message: "Couldn't search. Check your connection.",
                  onRetry: () {
                    _again();
                    search.retry();
                  },
                ),
              )
            : Reveal(child: _NoResults(onCleared: _again)),
      );
    }
    final lines = CardLines(MediaQuery.textScalerOf(context));
    return SliverLayoutBuilder(
      builder: (context, box) {
        final width = box.crossAxisExtent;
        final columns = ((width + _gap) / (_tileWidth(width) + _gap))
            .floor()
            .clamp(2, 12);
        final tile = (width - _gap * (columns - 1)) / columns;
        final skeletons = r.loading && r.items.isEmpty
            ? columns * 3
            : r.loadingMore
            ? columns
            : 0;
        return SliverMainAxisGroup(
          slivers: [
            SliverAnimatedOpacity(
              opacity: r.loading && r.items.isNotEmpty ? 0.5 : 1,
              duration: reduceMotion(context) ? Duration.zero : Motion.panel,
              sliver: FocusGroup.grid(
                key: widget.remote.grid,
                itemCount: r.items.length,
                columns: columns,
                child: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: _gap,
                    mainAxisSpacing: Space.s24,
                    mainAxisExtent: tile * 3 / 2 + PosterCard.textHeight(lines),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => i < r.items.length
                        ? _cascade.tile(
                            key: r.items[i].id,
                            index: i,
                            columns: columns,
                            child: _poster(r.items[i]),
                          )
                        : const CardSkeleton(aspectRatio: 2 / 3),
                    childCount: r.items.length + skeletons,
                  ),
                ),
              ),
            ),
            if (r.error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: Space.s24),
                  child: LoadError(
                    message: "Couldn't load more results.",
                    onRetry: () {
                      if (context.input == InputMode.remote) {
                        widget.remote.backToGrid();
                      }
                      search.retry();
                    },
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _NoResults extends ConsumerWidget {
  const _NoResults({required this.onCleared});

  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final q = ref.watch(searchProvider.select((s) => s.query));
    final filtered = q.filterCount > 0;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s64),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 40, color: c.foregroundMuted),
          const SizedBox(height: Space.s12),
          Text(
            'No titles found',
            textAlign: TextAlign.center,
            style: context.type.subtitle.copyWith(color: c.foreground),
          ),
          const SizedBox(height: Space.s4),
          Text(
            q.wellRatedOnly
                ? 'Sorting by rating lists titles with '
                      '${groupedCount(SearchQuery.ratedVotes)} votes or more.'
                : filtered
                ? 'Try another spelling or fewer filters.'
                : 'Try another spelling or a shorter title.',
            textAlign: TextAlign.center,
            style: context.type.bodySmall.copyWith(
              color: c.foregroundSecondary,
            ),
          ),
          if (filtered) ...[
            const SizedBox(height: Space.s16),
            SButton(
              label: 'Clear filters',
              icon: Icons.filter_alt_off_outlined,
              onPressed: () {
                onCleared();
                ref
                    .read(searchProvider.notifier)
                    .update((q) => q.withoutFilters());
              },
            ),
          ],
        ],
      ),
    );
  }
}
