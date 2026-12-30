import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../search/models.dart';

const _series = ['tvSeries', 'tvMiniSeries'];

/// Public catalog rows on the home page, each one IMDb request.
enum CatalogRow {
  trending('Trending now', 'Most watched this week'),
  newReleases('New releases', 'Movies out in the last few months'),
  popularSeries('Popular series'),
  popularMovies('Popular movies'),
  topRated('All-time greats', 'The highest rated movies and series'),
  action('Action'),
  comedy('Comedy'),
  sciFi('Sci-fi'),
  animation('Animation'),
  horror('Horror');

  const CatalogRow(this.title, [this.subtitle]);
  final String title;
  final String? subtitle;

  /// The search that carries on past the row's last title; null when Search
  /// cannot ask the same thing.
  SearchQuery? get search => switch (this) {
    popularSeries => const SearchQuery(
      kinds: {TitleKind.series, TitleKind.limitedSeries},
    ),
    popularMovies => const SearchQuery(kinds: {TitleKind.movie}),
    action ||
    comedy ||
    sciFi ||
    animation ||
    horror => SearchQuery(genres: {title == 'Sci-fi' ? 'Sci-Fi' : title}),
    trending || newReleases || topRated => null,
  };

  /// [refresh] skips cached responses.
  Future<List<ImdbTitle>> fetch(
    ImdbRepository imdb,
    CancelToken cancel, {
    bool refresh = false,
  }) async {
    Future<List<ImdbTitle>> search(ImdbSearchFilters filters) async =>
        (await imdb.searchTitles(
          filters,
          limit: 24,
          refresh: refresh,
          cancelToken: cancel,
        )).items;
    // Genre rows skip obscure or unreleased entries with few votes.
    ImdbSearchFilters genre(String id) =>
        ImdbSearchFilters(genres: [id], voteCount: ImdbRange(min: 5000));
    final now = DateTime.now();
    return switch (this) {
      trending => imdb.trendingTitles(
        limit: 30,
        refresh: refresh,
        cancelToken: cancel,
      ),
      newReleases => search(
        ImdbSearchFilters(
          typeIds: const ['movie'],
          releasedFrom: now.subtract(const Duration(days: 120)),
          releasedThrough: now,
          voteCount: ImdbRange(min: 2000),
        ),
      ),
      popularSeries => search(ImdbSearchFilters(typeIds: _series)),
      popularMovies => search(
        ImdbSearchFilters(
          typeIds: const ['movie'],
          releasedThrough: now,
          voteCount: ImdbRange(min: 1000),
        ),
      ),
      topRated => search(
        ImdbSearchFilters(
          voteCount: ImdbRange(min: 250000),
          sort: ImdbSort.rating,
          descending: true,
        ),
      ),
      action => search(genre('Action')),
      comedy => search(genre('Comedy')),
      sciFi => search(genre('Sci-Fi')),
      animation => search(genre('Animation')),
      horror => search(genre('Horror')),
    };
  }
}

/// Rows whose next load skips the cache, as the viewer asked for new ones.
final catalogRenewalProvider = Provider((ref) => <CatalogRow>{});

final catalogRowProvider = FutureProvider.family<List<ImdbTitle>, CatalogRow>((
  ref,
  row,
) {
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return row.fetch(
    ref.watch(imdbRepositoryProvider),
    cancel,
    refresh: ref.read(catalogRenewalProvider).remove(row),
  );
});

/// The spotlight rotates through the top of the trending chart.
final featuredTitlesProvider = FutureProvider<List<ImdbTitle>>((ref) async {
  final trending = await ref.watch(
    catalogRowProvider(CatalogRow.trending).future,
  );
  return trending.where((t) => t.poster != null).take(5).toList();
});
