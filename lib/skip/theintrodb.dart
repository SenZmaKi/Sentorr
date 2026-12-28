import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../player/models.dart';
import '../settings/skip_settings.dart';
import '../shared/net/cache_tiers.dart';
import '../tmdb/client.dart';
import '../tmdb/ids.dart';
import 'models.dart';

final _log = Logger('sentorr.skip.theintrodb');

/// Null in builds without a TMDB token: TheIntroDB is keyed by TMDB id.
final theIntroDbProvider = Provider<TheIntroDbClient?>(
  (ref) => tmdbReadToken.isEmpty
      ? null
      : TheIntroDbClient(
          ref.watch(networkClientProvider).dio,
          ref.watch(tmdbIdsProvider).find,
        ),
);

typedef TmdbLookup = Future<TmdbRef?> Function(
  String imdbId, {
  CancelToken? cancelToken,
});

/// Community timestamps from TheIntroDB (theintrodb.org). Reads need no key.
///
/// It reads season and episode in the numbering of the id it is given, and
/// ignores episode ids when reading. IMDb's numbering, which Sentorr uses,
/// differs from TMDB's for many anime and some older series, so each
/// episode's own IMDb id is mapped to TMDB's series id and numbering first.
class TheIntroDbClient {
  TheIntroDbClient(
    this.dio,
    this.tmdb, {
    this.endpoint = 'https://api.theintrodb.org/v4',
  });

  final Dio dio;
  final TmdbLookup tmdb;
  final String endpoint;

  Future<EpisodeSegments> segmentsFor(
    PlaybackItem item, {
    CancelToken? cancelToken,
  }) => segments(item.id, episode: item.isEpisode, cancelToken: cancelToken);

  /// Segments for the movie or episode with IMDb id [imdbId]. Empty when
  /// there are none, TMDB cannot place it or TheIntroDB cannot be reached;
  /// IMDb's numbers are never sent, since they can name another episode.
  Future<EpisodeSegments> segments(
    String imdbId, {
    required bool episode,
    CancelToken? cancelToken,
  }) async {
    final ref = await tmdb(imdbId, cancelToken: cancelToken);
    if (ref == null) return const EpisodeSegments();
    if (episode != (ref.season != null)) {
      _log.info(
        'TMDB places $imdbId as ${ref.tv ? 'a series' : 'a movie'}, not '
        '${episode ? 'an episode' : 'a movie'}; skipping TheIntroDB',
      );
      return const EpisodeSegments();
    }
    try {
      final response = await dio.get<Object?>(
        '$endpoint/media',
        queryParameters: {
          'tmdb_id': ref.id,
          'season': ?ref.season,
          'episode': ?ref.episode,
          // Adds the matched release's length.
          'details': true,
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.json,
          extra: cachedRequest(CacheTier.reference),
        ),
      );
      final json = response.data;
      if (json is! Map<String, dynamic>) return const EpisodeSegments();
      final found = {
        for (final (key, kind) in const [
          ('intro', SegmentKind.intro),
          ('recap', SegmentKind.recap),
          ('credits', SegmentKind.credits),
        ])
          kind: ?_segment(json[key], kind),
      };
      // Some submissions mark opening credits as the credits, which would
      // offer the next episode as this one starts.
      final length = json['group_duration_ms'];
      final credits = found[SegmentKind.credits];
      if (credits != null &&
          length is int &&
          credits.start.inMilliseconds < length / 2) {
        _log.info('TheIntroDB credits for $imdbId start at $credits; ignored');
        found.remove(SegmentKind.credits);
      }
      return EpisodeSegments(found);
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      // 404 is how it says it has nothing for this item.
      if (error.response?.statusCode == 404) return const EpisodeSegments();
      _log.info(
        'TheIntroDB lookup for $imdbId failed '
        '(${error.response?.statusCode ?? error.type.name}); '
        'skipping without its timestamps',
      );
      return const EpisodeSegments();
    }
  }

  /// The first of a list; a null start is the beginning and a null end is
  /// the end of the media, which only credits may have.
  Segment? _segment(Object? json, SegmentKind kind) {
    if (json is! List || json.firstOrNull is! Map<String, dynamic>) {
      return null;
    }
    final first = json.first as Map<String, dynamic>;
    final start = first['start_ms'] ?? 0, end = first['end_ms'];
    if (start is! int || (end == null && kind != SegmentKind.credits)) {
      return null;
    }
    if (end != null && (end is! int || end <= start)) return null;
    return Segment(
      kind,
      Duration(milliseconds: start),
      end == null ? null : Duration(milliseconds: end as int),
      SkipSource.theIntroDb,
    );
  }
}
