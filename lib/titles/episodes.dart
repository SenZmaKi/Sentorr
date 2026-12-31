import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/models.dart';

final _log = Logger('sentorr.titles');

/// A series and one of its season numbers.
typedef SeasonKey = (String seriesId, int season);

/// The season IMDb now lists episode [id] in, for a link whose own season
/// does not have it; null when it has none.
final episodeSeasonProvider = FutureProvider.autoDispose.family<int?, String>((
  ref,
  id,
) async {
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  final episode = await ref
      .watch(imdbRepositoryProvider)
      .getEpisode(id, cancelToken: cancel);
  return episode.seasonNumber;
});

/// The episodes of one season fetched so far.
class SeasonEpisodes {
  const SeasonEpisodes({
    this.items = const [],
    this.total,
    this.nextCursor,
    this.loading = false,
    this.loadingMore = false,
    this.error,
  });

  final List<ImdbEpisode> items;
  final int? total;
  final String? nextCursor;

  /// The first page is in flight; [items] are empty.
  final bool loading;
  final bool loadingMore;

  /// The most recent request's failure, first page or later.
  final Object? error;

  bool get hasMore => nextCursor != null;
}

final seasonEpisodesProvider =
    NotifierProvider.family<SeasonEpisodesNotifier, SeasonEpisodes, SeasonKey>(
      SeasonEpisodesNotifier.new,
    );

/// Pages through one season in air order. Kept once loaded, so switching
/// back to a season shows it at once; [revalidate] then picks up what IMDb
/// added since.
class SeasonEpisodesNotifier extends Notifier<SeasonEpisodes> {
  SeasonEpisodesNotifier(this.key);

  static const pageSize = 20;

  final SeasonKey key;
  CancelToken? _cancel;

  // When the pages held were last fetched from the start.
  DateTime? _checkedAt;

  @override
  SeasonEpisodes build() {
    ref.onDispose(() => _cancel?.cancel());
    Future.microtask(() => _fetch(more: false));
    return const SeasonEpisodes(loading: true);
  }

  void loadMore() {
    final s = state;
    if (!s.hasMore || s.loading || s.loadingMore || s.error != null) return;
    _fetch(more: true);
  }

  void retry() => _fetch(more: state.items.isNotEmpty);

  /// Asks IMDb again from the start, for a season that was empty.
  void reload() => _fetch(more: false, refresh: true);

  /// Fetches the pages shown again, in place, when they are [olderThan] the
  /// catalogue is trusted for: an airing season gains episodes. A failure
  /// leaves them as they were.
  Future<void> revalidate({
    Duration olderThan = const Duration(hours: 1),
  }) async {
    final before = state;
    final checked = _checkedAt;
    if (checked == null ||
        before.loading ||
        before.loadingMore ||
        before.error != null ||
        DateTime.now().difference(checked) < olderThan) {
      return;
    }
    // Not again while this runs, or for a while after it fails.
    _checkedAt = DateTime.now();
    final cancel = _cancel = CancelToken();
    try {
      final items = <ImdbEpisode>[];
      ImdbPage<ImdbEpisode> page;
      String? cursor;
      do {
        page = await _page(cursor, cancel, refresh: true);
        items.addAll(page.items);
        cursor = page.nextCursor;
      } while (cursor != null && items.length < before.items.length);
      if (cancel != _cancel || !ref.mounted) return;
      state = SeasonEpisodes(
        items: items,
        total: page.total ?? before.total,
        nextCursor: cursor,
      );
    } catch (error) {
      if (cancel != _cancel || !ref.mounted) return;
      _log.info(
        'Episodes of ${key.$1} season ${key.$2} could not be checked again; '
        'keeping those shown: $error',
      );
    }
  }

  Future<ImdbPage<ImdbEpisode>> _page(
    String? cursor,
    CancelToken cancel, {
    bool refresh = false,
  }) => ref
      .read(imdbRepositoryProvider)
      .getEpisodes(
        key.$1,
        key.$2,
        limit: pageSize,
        cursor: cursor,
        refresh: refresh,
        cancelToken: cancel,
      );

  Future<void> _fetch({required bool more, bool refresh = false}) async {
    _cancel?.cancel();
    final cancel = _cancel = CancelToken();
    final previous = state;
    state = more
        ? SeasonEpisodes(
            items: previous.items,
            total: previous.total,
            nextCursor: previous.nextCursor,
            loadingMore: true,
          )
        : const SeasonEpisodes(loading: true);
    try {
      final page = await _page(
        more ? previous.nextCursor : null,
        cancel,
        refresh: refresh,
      );
      if (cancel != _cancel || !ref.mounted) return;
      if (!more) _checkedAt = DateTime.now();
      state = SeasonEpisodes(
        items: more ? [...previous.items, ...page.items] : page.items,
        total: page.total ?? previous.total,
        nextCursor: page.nextCursor,
      );
    } catch (error, stack) {
      final cancelled = error is DioException && CancelToken.isCancel(error);
      if (cancel != _cancel || cancelled || !ref.mounted) return;
      _log.warning(
        'Episodes of ${key.$1} season ${key.$2} failed to load',
        error,
        stack,
      );
      state = SeasonEpisodes(
        items: more ? previous.items : const [],
        total: previous.total,
        nextCursor: more ? previous.nextCursor : null,
        error: error,
      );
    }
  }
}
