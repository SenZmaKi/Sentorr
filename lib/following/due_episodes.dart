import 'package:dio/dio.dart';

import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../player/models.dart';
import '../titles/airing.dart';
import 'models.dart';
import 'season_episodes.dart';

/// Episodes that are out of [followed] after the furthest watched, or
/// [after] when given, oldest first, at most [limit] of those [skip] lets
/// through, so skipped ones never hide later episodes. [refresh] skips
/// cached responses.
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
  final from = after ?? followed.reached;
  final today = now ?? DateTime.now();
  final details = await imdb.getTitleDetails(
    followed.id,
    previewLimit: 20,
    refresh: refresh,
    cancelToken: cancel,
  );
  final seasons = details.seasons.where((s) => s >= from.season).toList()
    ..sort();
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
        if (e.episodeNumber case final n?
            when compareEpisodes((season: season, episode: n), from) > 0)
          PlaybackItem.episode(details.title, e, season: season),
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
