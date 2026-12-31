import 'package:dio/dio.dart';

import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../titles/airing.dart';
import 'models.dart';
import 'season_episodes.dart';

export '../titles/airing.dart' show airDate;

/// An aired episode and the calendar day it is listed for.
class ReleasedEpisode {
  const ReleasedEpisode(this.number, this.episode, this.aired);
  final EpisodeNumber number;
  final ImdbEpisode episode;
  final DateTime aired;
}

/// The latest aired episode of a followed series and when its season began.
class SeriesUpdate {
  const SeriesUpdate({
    required this.series,
    required this.season,
    required this.episode,
    required this.aired,
    required this.seasonEpisodes,
    this.premiered,
    this.previous,
    this.premiere,
    this.previousSeasonFinale,
    this.released = const [],
  });

  final ImdbTitle series;
  final int season;
  final ImdbEpisode episode;

  /// The calendar days listed, as local dates; see [airDate] for whether
  /// an episode is out.
  final DateTime aired;
  final DateTime? premiered;
  final ImdbEpisode? premiere;
  final EpisodeNumber? previousSeasonFinale;

  /// Every aired episode of [season] and the season before it, oldest first.
  final List<ReleasedEpisode> released;

  /// Episodes listed for [season], aired or announced.
  final int seasonEpisodes;

  /// The episode before this one; null for a series premiere.
  final EpisodeNumber? previous;

  EpisodeNumber? get number => switch (episode.episodeNumber) {
    final n? => (season: season, episode: n),
    null => null,
  };
}

/// The newest aired episode of [seriesId]. Walks back from the newest
/// season, since an announced season can be listed before any of its
/// episodes air. [refresh] skips cached responses.
Future<SeriesUpdate?> latestEpisode(
  ImdbRepository imdb,
  String seriesId, {
  bool refresh = false,
  CancelToken? cancel,
}) async {
  final details = await imdb.getTitleDetails(
    seriesId,
    previewLimit: 20,
    refresh: refresh,
    cancelToken: cancel,
  );
  Future<ImdbPage<ImdbEpisode>> episodes(int season) =>
      seasonEpisodes(imdb, seriesId, season, refresh: refresh, cancel: cancel);
  final today = DateTime.now();
  final seasons = details.seasons.where((s) => s > 0).toList()..sort();
  for (final season in seasons.reversed) {
    final page = await episodes(season);
    final aired = _aired(
      page,
      season,
      today,
      all: allAired(details.title, now: today),
    );
    if (aired.isEmpty) continue;
    final latest = aired.last;
    final premiere = page.items.where((e) => e.episodeNumber == 1).firstOrNull;
    final before = seasons.where((s) => s < season).lastOrNull;
    // Without the season's first episode listed, nobody can be told to be
    // ready for it, so the season before does not matter.
    final earlier = before == null || premiere == null
        ? const <ReleasedEpisode>[]
        : // [season] has begun, so this one is over.
          _aired(await episodes(before), before, today, all: true);
    final finale = earlier.lastOrNull?.number;
    return SeriesUpdate(
      series: details.title,
      season: season,
      episode: latest.episode,
      aired: latest.aired,
      seasonEpisodes: page.total ?? page.items.length,
      premiered: premiere?.releaseDate?.dateTime,
      premiere: premiere,
      previousSeasonFinale: finale,
      previous: latest.number.episode > 1
          ? (season: season, episode: latest.number.episode - 1)
          : finale,
      released: [...earlier, ...aired],
    );
  }
  return null;
}

/// The numbered episodes of [page] that are out, in order; see
/// [airedEpisodesOf]. One without a full date is listed for the day of the
/// dated one after it, by which it was out, else of the one before.
List<ReleasedEpisode> _aired(
  ImdbPage<ImdbEpisode> page,
  int season,
  DateTime today, {
  required bool all,
}) {
  final out = [
    for (final e in airedEpisodesOf(page.items, all: all, now: today))
      if (e.episodeNumber != null) e,
  ]..sort((a, b) => a.episodeNumber! - b.episodeNumber!);
  DateTime? dayOf(ImdbEpisode e) => e.releaseDate?.dateTime;
  return [
    for (final (i, e) in out.indexed)
      if (dayOf(e) ??
              out.skip(i).map(dayOf).nonNulls.firstOrNull ??
              out.take(i).map(dayOf).nonNulls.lastOrNull
          case final day?)
        ReleasedEpisode((season: season, episode: e.episodeNumber!), e, day),
  ];
}
