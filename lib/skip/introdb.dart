import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../player/models.dart';
import '../settings/skip_settings.dart';
import '../shared/net/cache_tiers.dart';
import 'models.dart';

final _log = Logger('sentorr.skip.introdb');

final introDbProvider = Provider<IntroDbClient>(
  (ref) => IntroDbClient(ref.watch(networkClientProvider).dio),
);

/// Community timestamps from IntroDB (introdb.app). Reads need no key.
/// Data under the ODbL: "Contains data from IntroDB (introdb.app), available
/// under the ODbL."
class IntroDbClient {
  IntroDbClient(this.dio, {this.endpoint = 'https://api.introdb.app'});

  final Dio dio;
  final String endpoint;

  /// Uses IMDb's series numbering for episodes and the title id for movies.
  Future<EpisodeSegments> segmentsFor(
    PlaybackItem item, {
    CancelToken? cancelToken,
  }) => segments(
    item.series?.id ?? item.id,
    season: item.isEpisode ? item.season : null,
    episode: item.isEpisode ? item.episode : null,
    cancelToken: cancelToken,
  );

  /// Segments for an episode of [imdbId], or for a movie when [season] is
  /// null. Empty when IntroDB has nothing or cannot be reached.
  Future<EpisodeSegments> segments(
    String imdbId, {
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dio.get<Object?>(
        '$endpoint/segments',
        queryParameters: {
          'imdb_id': imdbId,
          if (season == null) 'is_movie': true,
          'season': ?season,
          'episode': ?episode,
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.json,
          extra: cachedRequest(CacheTier.reference),
        ),
      );
      final json = response.data;
      if (json is! Map<String, dynamic>) return const EpisodeSegments();
      return EpisodeSegments({
        for (final (key, kind) in const [
          ('intro', SegmentKind.intro),
          ('recap', SegmentKind.recap),
          ('outro', SegmentKind.credits),
          ('post_credits', SegmentKind.postCredits),
        ])
          kind: ?_segment(json[key], kind),
      });
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      _log.info(
        'IntroDB lookup for $imdbId failed '
        '(${error.response?.statusCode ?? error.type.name}); '
        'skipping without community timestamps',
      );
      return const EpisodeSegments();
    }
  }

  Segment? _segment(Object? json, SegmentKind kind) {
    if (json is! Map<String, dynamic>) return null;
    final start = json['start_ms'], end = json['end_ms'];
    if (start is! int || end is! int || end <= start) return null;
    return Segment(
      kind,
      Duration(milliseconds: start),
      Duration(milliseconds: end),
      SkipSource.introDb,
    );
  }
}
