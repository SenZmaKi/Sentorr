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

/// A movie as TMDB has it. [collectionId] names the series of films it
/// belongs to, if any; [released] is a `YYYY-MM-DD` date.
typedef TmdbMovie = ({
  String? imdbId,
  String? released,
  int? collectionId,
  String? collectionName,
});

/// Maps IMDb ids to TMDB ids through `/find`, and reads movie collections.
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
    final json = await _get('find/$imdbId', {
      'external_source': 'imdb_id',
    }, cancelToken);
    if (json == null) return null;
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

  /// The movie [id] names, a TMDB or IMDb id; null when TMDB has none.
  /// Throws [DioException] when TMDB cannot be asked.
  Future<TmdbMovie?> movie(String id) async {
    final json = await _getOrMissing('movie/$id');
    if (json == null) return null;
    final collection = json['belongs_to_collection'];
    final (collectionId, collectionName) = switch (collection) {
      {'id': final int id, 'name': final String name} => (id, name),
      _ => (null, null),
    };
    return (
      imdbId: _text(json['imdb_id']),
      released: _text(json['release_date']),
      collectionId: collectionId,
      collectionName: collectionName,
    );
  }

  /// The TMDB ids of [collection]'s movies, in no useful order; null when
  /// TMDB has no such collection. Throws [DioException] when TMDB cannot be
  /// asked.
  Future<List<int>?> collection(int collection) async {
    final json = await _getOrMissing('collection/$collection');
    if (json?['parts'] case final List<Object?> parts) {
      return [
        for (final part in parts)
          if (part case {'id': final int id}) id,
      ];
    }
    return null;
  }

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  Future<Map<String, dynamic>?> _getOrMissing(String path) async {
    try {
      return await _get(path);
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _get(
    String path, [
    Map<String, Object?>? query,
    CancelToken? cancelToken,
  ]) async {
    final response = await dio.get<Object?>(
      '$endpoint/$path',
      queryParameters: query,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.json,
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    final json = response.data;
    return json is Map<String, dynamic> ? json : null;
  }
}
