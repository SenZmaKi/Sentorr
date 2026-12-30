import 'package:dio/dio.dart';

import '../models.dart';
import '../diagnostics.dart';
import '../parsing.dart';
import 'source.dart';

class YtsSource implements DiagnosticTorrentSource {
  YtsSource(
    Dio dio, {
    this.endpointResolver,
    String endpoint = 'https://movies-api.accel.li/api/v2/list_movies.json',
    // ignore: prefer_initializing_formals
  }) : _endpoint = endpoint,
       client = SourceClient(dio);
  final SourceClient client;

  /// YTS reports no more seeders than this however many there are.
  static const seederCap = 100;
  final String _endpoint;
  final String Function()? endpointResolver;
  String get endpoint => endpointResolver?.call() ?? _endpoint;
  @override
  TorrentSourceId get id => TorrentSourceId.yts;
  @override
  bool supports(TorrentQuery query) => !query.isSeries && query.imdbId != null;
  @override
  Future<List<TorrentRelease>> search(
    TorrentQuery query, {
    CancelToken? cancelToken,
  }) async => searchWithDiagnostics(
    query,
    cancelToken: cancelToken,
    onRejected: (_) {},
  );

  @override
  Future<List<TorrentRelease>> searchWithDiagnostics(
    TorrentQuery query, {
    CancelToken? cancelToken,
    required void Function(TorrentRejection) onRejected,
  }) async {
    if (!supports(query)) return [];
    final json = await client.get(
      Uri.parse(
        endpoint,
      ).replace(queryParameters: {'query_term': query.imdbId!, 'limit': '50'}),
      cancelToken: cancelToken,
      isResult: (body) => _movies(body) != null,
    );
    final movies = _movies(json);
    if (movies == null) throw const SourceException('Unexpected YTS response');
    final results = <TorrentRelease>[];
    for (final movie in movies) {
      if (movie is! Map) {
        onRejected(TorrentRejection.invalidMetadata);
        continue;
      }
      if (movie['imdb_code'] != query.imdbId) {
        onRejected(TorrentRejection.identityMismatch);
        continue;
      }
      // The IMDb ID is the identity: YTS and IMDb can disagree on the year,
      // e.g. a festival premiere against the release.
      if (query.languages.isNotEmpty &&
          !query.languages.any(
            (l) =>
                normalizeLanguage(l) ==
                normalizeLanguage('${movie['language']}'),
          )) {
        onRejected(TorrentRejection.languageUnconfirmed);
        continue;
      }
      final torrents = movie['torrents'];
      if (torrents is! List) {
        onRejected(TorrentRejection.invalidMetadata);
        continue;
      }
      for (final row in torrents) {
        if (row is! Map) {
          onRejected(TorrentRejection.invalidMetadata);
          continue;
        }
        final hash = infoHash(row['hash']);
        final seeds = integer(row['seeds']), size = integer(row['size_bytes']);
        if (hash == null || seeds == null || size == null || size <= 0) {
          onRejected(TorrentRejection.invalidMetadata);
          continue;
        }
        if (seeds <= 0) {
          onRejected(TorrentRejection.noSeeders);
          continue;
        }
        final name =
            '${movie['title'] ?? query.title} (${movie['year']}) ${row['quality']} ${row['type'] ?? ''}';
        results.add(
          TorrentRelease(
            source: id,
            name: name,
            infoHash: hash,
            magnet: magnetFor(hash, name),
            torrentUrls: [?torrentHttpUrl(row['url'], Uri.parse(endpoint))],
            seeders: seeds,
            seederCount: seeds >= seederCap
                ? SeederCount.capped
                : SeederCount.exact,
            sizeBytes: size,
            resolution: resolutionOf('${row['quality']}'),
            uploadedAt: unixDate(row['date_uploaded_unix']),
          ),
        );
      }
    }
    return results;
  }
}

/// The movies of a well-formed YTS answer, empty for an explicit zero
/// count. Caching uses the same check, so a broken answer is not replayed.
List<Object?>? _movies(Object? json) {
  if (json is! Map || json['status'] != 'ok') return null;
  final data = json['data'];
  if (data is! Map) return null;
  final movies = data['movies'];
  if (movies is List) return movies;
  return movies == null && integer(data['movie_count']) == 0 ? const [] : null;
}
