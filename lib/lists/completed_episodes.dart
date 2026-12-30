import '../following/models.dart';
import '../following/season_episodes.dart';
import '../imdb/repository.dart';
import '../titles/airing.dart';

/// The furthest aired episode, including paged seasons and announced seasons
/// with no aired episodes. Completion never marks future episodes watched.
Future<EpisodeNumber?> completedThrough(ImdbRepository imdb, String id) async {
  final details = await imdb.getTitleDetails(id);
  final seasons = details.seasons.toList()..sort();
  final all = allAired(details.title);
  for (final season in seasons.reversed) {
    final page = await seasonEpisodes(imdb, id, season);
    final last = lastAiredOf(page.items, all: all);
    if (last > 0) return (season: season, episode: last);
  }
  return null;
}
