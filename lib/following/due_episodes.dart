import 'package:dio/dio.dart';

import '../imdb/repository.dart';
import '../player/models.dart';
import 'latest_episode.dart';
import 'models.dart';

/// What comes next in [followed], oldest first: the episode watched last
/// when it was left partway, then the aired ones after it that are not
/// watched yet. In a rewatch they follow whether watched before or not.
///
/// With [after], every aired episode after that one that is not watched.
/// Specials, and episodes without a number or a date, never come next.
/// At most [limit] of those [skip] lets through, so skipped ones never hide
/// later episodes. [refresh] skips cached responses.
Future<List<PlaybackItem>> dueEpisodes(
  ImdbRepository imdb,
  FollowedSeries followed, {
  EpisodeNumber? after,
  int limit = 20,
  bool refresh = false,
  DateTime? now,
  bool Function(PlaybackItem item)? skip,
  CancelToken? cancel,
}) async {
  final place = after == null ? followed.place : null;
  final from = after ?? place?.number ?? FollowedSeries.notStarted;
  bool wanted(PlaybackItem item, EpisodeNumber number) {
    final order = compareEpisodes(number, from);
    if (order == 0) return place?.finished == false;
    return order > 0 && ((place?.again ?? false) || !followed.watchedItem(item));
  }

  final today = now ?? DateTime.now();
  final details = await imdb.getTitleDetails(
    followed.id,
    previewLimit: 20,
    refresh: refresh,
    cancelToken: cancel,
  );
  final seasons = details.seasons
      .where((s) => s > 0 && s >= from.season)
      .toList()
    ..sort();
  final due = <PlaybackItem>[];
  for (final season in seasons) {
    final cursors = <String>{};
    String? cursor;
    do {
      final page = await imdb.getEpisodes(
        followed.id,
        season,
        limit: 50,
        cursor: cursor,
        refresh: refresh,
        cancelToken: cancel,
      );
      for (final e in page.items) {
        final n = e.episodeNumber;
        final aired = airDate(e.releaseDate);
        if (n == null || aired == null || aired.isAfter(today)) continue;
        final item = PlaybackItem.episode(details.title, e, season: season);
        if (!wanted(item, (season: season, episode: n)) ||
            (skip?.call(item) ?? false)) {
          continue;
        }
        due.add(item);
        if (due.length >= limit) return due;
      }
      cursor = page.nextCursor;
      if (cursor != null && !cursors.add(cursor)) {
        throw const FormatException('Repeated episode page cursor');
      }
    } while (cursor != null);
  }
  return due;
}

/// Every aired episode of [followed] not watched yet, those skipped on the
/// way included: their number is how many are left. At most [limit].
Future<List<PlaybackItem>> unwatchedEpisodes(
  ImdbRepository imdb,
  FollowedSeries followed, {
  int limit = 10000,
  CancelToken? cancel,
}) {
  final before = followed.before;
  return dueEpisodes(
    imdb,
    followed,
    // Everything up to there was watched, so it need not be listed.
    after: before != null && before.unbroken && !followed.marks.hasUnwatched
        ? before.reached.episode > 0
              ? (
                  season: before.reached.season,
                  episode: before.reached.episode - 1,
                )
              : before.reached
        : FollowedSeries.notStarted,
    limit: limit,
    cancel: cancel,
  );
}
