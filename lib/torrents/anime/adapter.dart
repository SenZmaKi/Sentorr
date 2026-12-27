import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../../imdb/repository.dart';
import '../models.dart';
import 'numbering.dart';
import 'profiles.dart';
import 'query.dart';

export 'profiles.dart';
export 'query.dart';

final _log = Logger('sentorr.torrents.anime');

class AnimeTorrentAdapter {
  AnimeTorrentAdapter(this.imdb, {this.profiles = animeProfiles});
  final ImdbRepository imdb;
  final Map<String, AnimeProfile> profiles;

  Future<AnimeTorrentQuery?> adapt(
    TorrentQuery query, {
    CancelToken? cancelToken,
  }) async {
    final profile = profiles[query.imdbId];
    if (profile == null ||
        !query.hasGenre('Animation') ||
        query.season == null ||
        query.season! < 1 ||
        query.episode == null ||
        query.episode! < 1 ||
        query.episodeImdbId == null ||
        !profile.titles.any(
          (title) =>
              normalizeAnimeTitle(title) == normalizeAnimeTitle(query.title),
        )) {
      return null;
    }
    try {
      final details = await imdb.getTitleDetails(
        query.imdbId!,
        previewLimit: 1,
        cancelToken: cancelToken,
      );
      final episode = await imdb.getEpisode(
        query.episodeImdbId!,
        cancelToken: cancelToken,
      );
      if (episode.title.id != query.episodeImdbId ||
          episode.seasonNumber != query.season ||
          episode.episodeNumber != query.episode ||
          !details.seasons.contains(query.season)) {
        throw const FormatException(
          'IMDb identity or episode numbering changed',
        );
      }
      AnimeNumbering? numbering;
      try {
        numbering = await profile.numbering.resolve(
          imdb,
          details,
          query.season!,
          query.episode!,
          cancelToken,
        );
      } catch (error) {
        if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
        _log.info(
          'Bare-number anime search refused for ${query.imdbId}: $error; '
          'keeping season-based title searches',
        );
      }
      final adapted = AnimeTorrentQuery(query, profile, numbering);
      _log.info(
        'Anime searches for ${query.searchText}: ${adapted.searchTexts.join("; ")}',
      );
      return adapted;
    } catch (error) {
      if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
      _log.info(
        'Anime adaptation unavailable for ${query.imdbId}: $error; '
        'using the original season-based search',
      );
      return null;
    }
  }
}
