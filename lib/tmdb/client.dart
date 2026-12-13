import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

final _log = Logger('sentorr.tmdb');

/// TMDB's v4 read access token. Features needing TMDB ids are hidden
/// without it.
const tmdbReadToken = String.fromEnvironment('TMDB_READ_ACCESS_TOKEN');

/// A TMDB movie or series, or an episode by the series' id and TMDB's own
/// numbering, which can differ from IMDb's. Movie and TV ids are separate
/// namespaces.
typedef TmdbRef = ({bool tv, int id, int? season, int? episode});

/// Maps IMDb ids to TMDB ids through `/find`.
class TmdbClient {
  TmdbClient(
    this.dio, {
    this.token = tmdbReadToken,
    this.endpoint = 'https://api.themoviedb.org/3',
  });

  final Dio dio;
  final String token;
  final String endpoint;

  /// The movie, series or episode [imdbId] names, or null when TMDB has
  /// none. Throws [DioException] when TMDB cannot be asked, so a miss is
  /// never cached for an outage.
  Future<TmdbRef?> find(String imdbId, {CancelToken? cancelToken}) async {
    final response = await dio.get<Object?>(
      '$endpoint/find/$imdbId',
      queryParameters: {'external_source': 'imdb_id'},
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.json,
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    final json = response.data;
    if (json is! Map<String, dynamic>) return null;
    if (json['tv_episode_results'] case [
      {
        'show_id': final int id,
        'season_number': final int season,
        'episode_number': final int episode,
      },
      ...,
    ]) {
      return (tv: true, id: id, season: season, episode: episode);
    }
    for (final (key, tv) in const [
      ('movie_results', false),
      ('tv_results', true),
    ]) {
      if (json[key] case [{'id': final int id}, ...]) {
        return (tv: tv, id: id, season: null, episode: null);
      }
    }
    _log.info('TMDB has no title for $imdbId');
    return null;
  }
}
