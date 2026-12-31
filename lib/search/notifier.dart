import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../shared/net/online.dart';
import 'best_matches.dart';
import 'models.dart';
import 'term.dart';

final _log = Logger('sentorr.search');

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

/// Owns the search query and its paged IMDb results. Typing is debounced;
/// filter and sort changes search at once. Each new request cancels the
/// last, so a slow stale response never replaces a newer one.
class SearchNotifier extends Notifier<SearchState> {
  static const pageSize = 30;
  static const termDelay = Duration(milliseconds: 400);

  /// How old results may be before returning to them searches again.
  static const staleAfter = Duration(hours: 1);

  Timer? _debounce;
  CancelToken? _cancel;

  /// The query the shown results answer. Typing changes [SearchState.query]
  /// before its debounced search runs, and a later page must continue the
  /// cursor of the query that produced it.
  SearchQuery? _shown;
  DateTime? _shownAt;

  @override
  SearchState build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _cancel?.cancel();
    });
    ref.listen(onlineProvider, (was, online) {
      if (online && was == false && state.results.error != null) retry();
    });
    // State is readable only after build returns.
    scheduleMicrotask(_search);
    return const SearchState();
  }

  void setTerm(String term) {
    final changed = term.trim() != state.query.term.trim();
    state = SearchState(
      query: state.query.copyWith(term: term),
      results: state.results,
    );
    if (!changed) return;
    _debounce?.cancel();
    _debounce = Timer(termDelay, _searchTerm);
  }

  /// Searches a typed term now rather than after the pause.
  void submit() {
    if (!(_debounce?.isActive ?? false)) return;
    _debounce!.cancel();
    _searchTerm();
  }

  /// Typing back to the shown term keeps its results and pages.
  void _searchTerm() {
    final r = state.results;
    final answered =
        !r.loading &&
        r.error == null &&
        _shown?.searched == state.query.searched;
    if (!answered) _search();
  }

  /// Called on returning to the page: retries a failure, and refreshes old
  /// results unless the viewer is partway down them.
  void resume({required bool atTop}) {
    final r = state.results;
    if (r.loading || r.loadingMore) return;
    if (r.error != null) return retry();
    final at = _shownAt;
    if (atTop && at != null && DateTime.now().difference(at) > staleAfter) {
      _search();
    }
  }

  void update(SearchQuery Function(SearchQuery query) change) {
    _debounce?.cancel();
    state = SearchState(query: change(state.query), results: state.results);
    _search();
  }

  /// Picking an ordering also picks its natural direction.
  void sortBy(ImdbSort sort) => update(
    (q) => q.copyWith(sort: sort, descending: sort.naturallyDescending),
  );

  void loadMore() {
    final r = state.results;
    if (!r.hasMore || r.loading || r.loadingMore || r.error != null) return;
    _fetch(more: true);
  }

  void retry() => state.results.items.isEmpty ? _search() : _fetch(more: true);

  void _search() => _fetch(more: false);

  Future<void> _fetch({required bool more}) async {
    _cancel?.cancel();
    final cancel = _cancel = CancelToken();
    final previous = state.results;
    final query = more ? _shown ?? state.query : state.query;
    _setResults(
      SearchResults(
        items: previous.items,
        people: previous.people,
        closest: previous.closest,
        total: previous.total,
        nextCursor: more ? previous.nextCursor : null,
        loading: !more,
        loadingMore: more,
      ),
    );
    try {
      final imdb = ref.read(imdbRepositoryProvider);
      // Asked for together; best matches never fail.
      final matches = more ? null : findBestMatches(imdb, query, cancel);
      final page = await imdb.searchTitles(
        query.toFilters(),
        limit: pageSize,
        cursor: more ? previous.nextCursor : null,
        cancelToken: cancel,
      );
      final best = await matches;
      if (cancel != _cancel || !ref.mounted) return;
      _shown = query;
      _shownAt = DateTime.now();
      _log.fine(
        'Search${more ? ' (more)' : ''}: '
        '${page.items.length} of ${page.total ?? '?'} titles',
      );
      _setResults(
        best == null
            ? _nextPage(previous, page)
            : _firstPage(query, page, best),
      );
    } catch (error, stack) {
      final cancelled = error is DioException && CancelToken.isCancel(error);
      if (cancel != _cancel || cancelled || !ref.mounted) return;
      _log.warning('Search failed', error, stack);
      _setResults(
        SearchResults(
          items: more ? previous.items : const [],
          people: more ? previous.people : const [],
          closest: more && previous.closest,
          total: more ? previous.total : null,
          nextCursor: more ? previous.nextCursor : null,
          error: error,
        ),
      );
    }
  }

  /// Best matches lead by relevance. Under any other order they would break
  /// it, so they only stand in when nothing else was found.
  SearchResults _firstPage(
    SearchQuery query,
    ImdbPage<ImdbTitle> page,
    BestMatches best,
  ) {
    final exact = page.items.isNotEmpty || page.nextCursor != null;
    final lead = query.byRelevance || !exact
        ? best.titles
        : const <ImdbTitle>[];
    final items = _joined(lead, page.items);
    return SearchResults(
      items: items,
      people: best.people,
      closest: !exact && lead.isNotEmpty && imdbIdIn(query.term) == null,
      total: _total(page.total, items, page.nextCursor),
      nextCursor: page.nextCursor,
    );
  }

  SearchResults _nextPage(SearchResults previous, ImdbPage<ImdbTitle> page) {
    final items = _joined(previous.items, page.items);
    return SearchResults(
      items: items,
      people: previous.people,
      closest: previous.closest,
      total: _total(page.total ?? previous.total, items, page.nextCursor),
      nextCursor: page.nextCursor,
    );
  }

  /// Pages overlap best matches, and each other when IMDb's ranking shifts.
  static List<ImdbTitle> _joined(List<ImdbTitle> shown, List<ImdbTitle> next) {
    final seen = {for (final t in shown) t.id};
    return [...shown, ...next.where((t) => seen.add(t.id))];
  }

  /// IMDb's total does not count best matches it would not have found.
  static int? _total(int? total, List<ImdbTitle> items, String? next) =>
      next == null ? items.length : total;

  // The query may have moved on (typing) while results were in flight.
  void _setResults(SearchResults results) =>
      state = SearchState(query: state.query, results: results);
}
