import '../following/models.dart';
import '../following/season_episodes.dart';
import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../titles/airing.dart';

/// Every episode of series [id] that is out, oldest first, up to and
/// including [through] when given. Paged seasons are read in full, and
/// announced episodes are left out, so nothing still to air is marked.
Future<List<EpisodeRef>> airedRefs(
  ImdbRepository imdb,
  String id, {
  EpisodeNumber? through,
}) async {
  final details = await imdb.getTitleDetails(id);
  final seasons = [
    for (final s in details.seasons)
      if (through == null || (s > 0 && s <= through.season)) s,
  ]..sort();
  final found = <List<EpisodeRef>>[];
  // A season is over once a later one has begun, so go from the last.
  var over = allAired(details.title);
  for (final season in seasons.reversed) {
    final page = await seasonEpisodes(imdb, id, season);
    final aired = airedEpisodesOf(page.items, all: over && season > 0);
    if (aired.isNotEmpty) over = true;
    found.add([
      for (final e in aired)
        if (through == null ||
            season < through.season ||
            (e.episodeNumber != null && e.episodeNumber! <= through.episode))
          episodeRef(e, season),
    ]);
  }
  return [for (final season in found.reversed) ...season];
}

EpisodeRef episodeRef(ImdbEpisode e, int season) =>
    (id: e.title.id, season: season, episode: e.episodeNumber);
