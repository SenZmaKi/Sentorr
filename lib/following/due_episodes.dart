import 'package:dio/dio.dart';

import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../player/models.dart';
import '../titles/airing.dart';
import 'models.dart';
import 'season_episodes.dart';

/// What comes next in [followed], oldest first: the episode watched last
/// when it was left partway, then the aired ones after it that are not
/// watched yet. In a rewatch they follow whether watched before or not.
///
/// With [after], every aired episode after that one that is not watched.
/// Specials, and episodes without a number, never come next.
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
    return order > 0 &&
        ((place?.again ?? false) || !followed.watchedItem(item));
  }

  final today = now ?? DateTime.now();
  final details = await imdb.getTitleDetails(
    followed.id,
    previewLimit: 20,
    refresh: refresh,
    cancelToken: cancel,
  );
  final seasons =
      details.seasons.where((s) => s > 0 && s >= from.season).toList()..sort();
  final due = <PlaybackItem>[];
  // Undated episodes ending a season, out only once a later season is.
  var held = const <PlaybackItem>[];
  for (final season in seasons) {
    final page = await seasonEpisodes(
      imdb,
      followed.id,
      season,
      refresh: refresh,
      cancel: cancel,
    );
    List<PlaybackItem> left(Iterable<ImdbEpisode> episodes) => [
      for (final e in episodes)
        if (e.episodeNumber case final n?)
          if (PlaybackItem.episode(details.title, e, season: season)
              case final item when wanted(item, (season: season, episode: n)))
            item,
    ];
    final aired = airedEpisodesOf(
      page.items,
      all: allAired(details.title, now: today),
      now: today,
    );
    final open = [
      for (final e in page.items)
        if (!aired.contains(e) && !isUpcoming(e, now: today)) e,
    ];
    for (final item in [if (aired.isNotEmpty) ...held, ...left(aired)]) {
      if (skip?.call(item) ?? false) continue;
      due.add(item);
      if (due.length >= limit) return due;
    }
    held = [if (aired.isEmpty) ...held, ...left(open)];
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
