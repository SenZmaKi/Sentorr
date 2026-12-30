import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../collections/models.dart';
import '../imdb/models.dart';
import '../imdb/repository.dart';
import 'models.dart';

final _log = Logger('sentorr.player.queue');

/// What the viewer asked to play.
sealed class PlayRequest {
  const PlayRequest();

  /// The title whose artwork and name represent the request while it loads.
  ImdbTitle get subject;
}

/// A movie, or a series from its first episode.
class PlayTitle extends PlayRequest {
  const PlayTitle(this.title, {this.season});
  final ImdbTitle title;

  /// Start a series at this season's first episode instead of the first.
  final int? season;

  @override
  ImdbTitle get subject => title;
}

/// One episode of a series, continuing through the season after it.
class PlayEpisode extends PlayRequest {
  const PlayEpisode(this.series, this.episode, {this.season});
  final ImdbTitle series;
  final ImdbEpisode episode;
  final int? season;

  @override
  ImdbTitle get subject => episode.title;
}

/// Turns a request into a queue: a season of episodes, or a movie within
/// its collection and then recommendations, the way a viewer would keep
/// watching.
class QueueBuilder {
  QueueBuilder(this._imdb, this._details, {this.collection});

  /// How long the queue waits to learn a movie's collection.
  static const _collectionWait = Duration(seconds: 10);

  static const _maxEpisodes = 100;

  /// How far a long season is paged to find a requested later episode.
  static const _maxListing = 1000;
  static const _maxRecommendations = 6;

  final ImdbRepository _imdb;
  final Future<ImdbTitleDetails> Function(String id) _details;

  /// The collection a movie belongs to; null where none are known.
  final Future<MovieCollection?> Function(String id)? collection;

  /// A queue that can start playing before anything is fetched, or null when
  /// the first item is not yet known (a series' first episode).
  PlayQueue? immediate(PlayRequest request) => switch (request) {
    PlayTitle(:final title) when title.canHaveEpisodes == true => null,
    PlayTitle(:final title) => PlayQueue(
      items: [_movie(title)],
      index: 0,
      kind: QueueKind.recommendations,
    ),
    PlayEpisode(:final series, :final episode, :final season) => PlayQueue(
      items: [_episode(series, episode, season)],
      index: 0,
      kind: QueueKind.episodes,
    ),
  };

  /// The full queue, positioned on the requested item.
  Future<PlayQueue> resolve(PlayRequest request, CancelToken cancel) async {
    switch (request) {
      case PlayTitle(:final title, :final season)
          when title.canHaveEpisodes == true:
        final seasons = await _seasons(title.id);
        if (seasons.isEmpty) throw StateError('${title.title} has no seasons');
        final first =
            season ??
            seasons.firstWhere((s) => s > 0, orElse: () => seasons[0]);
        return _season(title, first, seasons, cancel, startAt: null);
      case PlayTitle(:final title):
        // Both at once; the collection never fails, only goes missing.
        final collecting = _collection(title.id);
        final details = await _details(title.id);
        final collection = await collecting;
        final films = [
          for (final t in collection?.titles ?? [details.title])
            if (t.id == title.id || collection!.released.contains(t.id)) t,
        ];
        final queued = {for (final t in films) t.id};
        final more = details.recommendations.items
            .where((t) => t.canHaveEpisodes != true && !queued.contains(t.id))
            .take(_maxRecommendations);
        return PlayQueue(
          items: [for (final t in films.followedBy(more)) _movie(t)],
          index: films.indexWhere((t) => t.id == title.id),
          kind: collection == null
              ? QueueKind.recommendations
              : QueueKind.collection,
          collection: collection,
        );
      case PlayEpisode(:final series, :final episode, :final season):
        final number = episode.seasonNumber ?? season ?? 1;
        final seasons = await _seasons(series.id);
        return _season(
          series,
          number,
          seasons,
          cancel,
          startAt: _episode(series, episode, number),
        );
    }
  }

  /// [id]'s collection, or null when it has none or is not known in time:
  /// the queue then carries on with recommendations alone.
  Future<MovieCollection?> _collection(String id) async {
    try {
      return await collection?.call(id).timeout(_collectionWait);
    } catch (error) {
      _log.info('Queueing $id without its collection: $error');
      return null;
    }
  }

  /// Appends the season after the last one loaded.
  Future<PlayQueue> extend(PlayQueue queue, CancelToken cancel) async {
    final season = queue.nextSeason;
    final series = queue.current.series;
    if (season == null || series == null) return queue;
    final seasons = await _seasons(series.id);
    final episodes = await _episodes(series, season, cancel);
    return queue.extended(episodes, nextSeason: _after(seasons, season));
  }

  Future<PlayQueue> _season(
    ImdbTitle series,
    int season,
    List<int> seasons,
    CancelToken cancel, {
    required PlaybackItem? startAt,
  }) async {
    final items = await _episodes(series, season, cancel, find: startAt?.id);
    var index = startAt == null
        ? 0
        : items.indexWhere((item) => item.id == startAt.id);
    if (index < 0) {
      // The requested episode is missing from the listing; keep it playing.
      items.insert(0, startAt!);
      index = 0;
    }
    if (items.isEmpty) throw StateError('Season $season has no episodes');
    return PlayQueue(
      items: items,
      index: index,
      kind: QueueKind.episodes,
      nextSeason: _after(seasons, season),
    );
  }

  Future<List<PlaybackItem>> _episodes(
    ImdbTitle series,
    int season,
    CancelToken cancel, {
    String? find,
  }) async {
    final items = <PlaybackItem>[];
    String? cursor;
    do {
      final page = await _imdb.getEpisodes(
        series.id,
        season,
        limit: 50,
        cursor: cursor,
        cancelToken: cancel,
      );
      items.addAll(page.items.map((e) => _episode(series, e, season)));
      cursor = page.nextCursor;
    } while (cursor != null &&
        (items.length < _maxEpisodes ||
            // Keep paging for the requested episode, so the queue continues
            // after it rather than restarting the season.
            (find != null &&
                items.length < _maxListing &&
                !items.any((item) => item.id == find))));
    return items;
  }

  Future<List<int>> _seasons(String id) async =>
      [...(await _details(id)).seasons]..sort();

  int? _after(List<int> seasons, int season) =>
      seasons.where((s) => s > season).firstOrNull;

  PlaybackItem _movie(ImdbTitle title) => PlaybackItem(title: title);

  PlaybackItem _episode(ImdbTitle series, ImdbEpisode e, int? season) =>
      PlaybackItem.episode(series, e, season: season);
}
