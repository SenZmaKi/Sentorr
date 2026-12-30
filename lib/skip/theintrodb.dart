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
      final credits = _segments(json['credits'], SegmentKind.credits);
      // Some submissions mark opening credits as the credits, which would
      // offer the next episode as this one starts.
      final length = json['group_duration_ms'];
      if (length is int) {
        credits.removeWhere((s) {
          final opening = s.start.inMilliseconds < length / 2;
          if (opening) {
            _log.info('TheIntroDB credits for $imdbId start at $s; ignored');
          }
          return opening;
        });
      }
      return EpisodeSegments({
        SegmentKind.intro: ?_segments(
          json['intro'],
          SegmentKind.intro,
        ).firstOrNull,
        SegmentKind.recap: ?_segments(
          json['recap'],
          SegmentKind.recap,
        ).firstOrNull,
        SegmentKind.credits: ?credits.firstOrNull,
      }, _resumed(credits));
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

  /// Credits rolling again after the first ones end, as around a mid-credits
  /// scene. Overlapping entries are other takes on the same credits.
  List<Segment> _resumed(List<Segment> credits) {
    var end = credits.firstOrNull?.end;
    final rolls = <Segment>[];
    for (final s
        in credits.skip(1).toList()
          ..sort((a, b) => a.start.compareTo(b.start))) {
      if (end == null) break;
      if (s.start < end) continue;
      rolls.add(s);
      end = s.end;
    }
    return rolls;
  }

  /// A null start is the beginning and a null end is the end of the media,
  /// which only credits may have. Malformed entries are dropped.
  List<Segment> _segments(Object? json, SegmentKind kind) => [
    if (json is List)
      for (final entry in json) ?_segment(entry, kind),
  ];

  Segment? _segment(Object? json, SegmentKind kind) {
    if (json is! Map<String, dynamic>) return null;
    final start = json['start_ms'] ?? 0, end = json['end_ms'];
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
