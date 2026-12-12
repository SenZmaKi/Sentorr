import 'package:dio/dio.dart';

import '../imdb/models.dart';
import '../imdb/repository.dart';
import 'models.dart';
import 'season_episodes.dart';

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

  /// Episodes listed for [season], aired or announced.
  final int seasonEpisodes;

  /// The episode before this one; null for a series premiere.
  final EpisodeNumber? previous;

  EpisodeNumber? get number => switch (episode.episodeNumber) {
    final n? => (season: season, episode: n),
    null => null,
  };
}

/// The moment an episode dated [date] counts as aired, the same for every
/// viewer: once that day has ended in US Pacific time (its standard UTC−8,
/// the latest US broadcast zone). Counting from local midnight would show
/// viewers far ahead of US time episodes before they air. Null undated.
DateTime? airDate(ImdbDate? date) {
  final (year, month, day) = (date?.year, date?.month, date?.day);
  if (year == null || month == null || day == null) return null;
  return DateTime.utc(year, month, day + 1, 8);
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
    final aired = [
      for (final e in page.items)
        if ((airDate(e.releaseDate), e.releaseDate?.dateTime)
            case (final aired?, final date?) when !aired.isAfter(today))
          (e, date),
    ];
    if (aired.isEmpty) continue;
    final (episode, date) = aired.reduce(
      (a, b) => (b.$1.episodeNumber ?? 0) > (a.$1.episodeNumber ?? 0) ? b : a,
    );
    final premiere = page.items.where((e) => e.episodeNumber == 1).firstOrNull;
    return SeriesUpdate(
      series: details.title,
      season: season,
      episode: episode,
      aired: date,
      seasonEpisodes: page.total ?? page.items.length,
      premiered: premiere?.releaseDate?.dateTime,
      premiere: premiere,
      previousSeasonFinale: premiere == null
          ? null
          : await _previous(season, premiere, seasons, episodes),
      previous: await _previous(season, episode, seasons, episodes),
    );
  }
  return null;
}

/// A season premiere follows the last episode of the season before.
Future<EpisodeNumber?> _previous(
  int season,
  ImdbEpisode episode,
  List<int> seasons,
  Future<ImdbPage<ImdbEpisode>> Function(int season) episodes,
) async {
  final n = episode.episodeNumber;
  if (n == null) return null;
  if (n > 1) return (season: season, episode: n - 1);
  final before = seasons.where((s) => s < season).lastOrNull;
  if (before == null) return null;
  final page = await episodes(before);
  final today = DateTime.now();
  final last = page.items
      .where((e) => airDate(e.releaseDate)?.isAfter(today) == false)
      .map((e) => e.episodeNumber ?? 0)
      .fold(0, _max);
  final count = last;
  return count > 0 ? (season: before, episode: count) : null;
}

int _max(int a, int b) => a > b ? a : b;
