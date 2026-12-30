import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../shared/net/response_size_limit.dart';
import '../imdb/repository.dart';
import 'anime/adapter.dart';
import 'models.dart';
import 'seeder_check.dart';
import 'source_health.dart';
import 'diagnostics.dart';
import 'sources/bitsearch.dart';
import 'sources/nyaa.dart';
import 'sources/pirate_bay.dart';
import 'sources/source.dart';
import 'sources/yts.dart';

final _log = Logger('sentorr.torrents');

class TorrentRepository {
  TorrentRepository(
    Iterable<TorrentSource> sources, {
    this.beforeSearch,
    this.seederCheck,
    SourceHealth? health,
    this.patience = SearchPatience.new,
  }) : sources = List.unmodifiable(sources),
       health = health ?? SourceHealth() {
    if (this.sources.map((s) => s.id).toSet().length != this.sources.length) {
      throw ArgumentError('Duplicate source identifiers');
    }
  }
  factory TorrentRepository.defaults(Dio dio) => TorrentRepository([
    PirateBaySource(dio),
    YtsSource(dio),
    BitsearchSource(dio),
    NyaaSource(dio, animeAdapter: AnimeTorrentAdapter(ImdbRepository(dio))),
  ]);
  final List<TorrentSource> sources;
  final Future<void> Function()? beforeSearch;

  /// Looks up the seeder counts sources cannot vouch for; null keeps them.
  final SeederCheck? seederCheck;
  final SourceHealth health;
  final SearchPatience Function() patience;

  /// The same repository searching only the sources [enabled] allows.
  TorrentRepository only(bool Function(TorrentSourceId id) enabled) =>
      TorrentRepository(
        sources.where((s) => enabled(s.id)),
        beforeSearch: beforeSearch,
        seederCheck: seederCheck,
        health: health,
        patience: patience,
      );

  Future<TorrentSearchResult> search(
    TorrentQuery query, {
    CancelToken? cancelToken,
  }) async {
    void checkCancelled() {
      if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    }

    checkCancelled();
    // A superseded search stops waiting; the shared refresh carries on.
    // Always yields once, so a lookup that already found a local or paired
    // copy cancels before any source is contacted.
    final refresh = beforeSearch?.call() ?? Future<void>.value();
    await Future.any([refresh, ?cancelToken?.whenCancel]);
    checkCancelled();
    final clock = Stopwatch()..start();
    // Nobody left to ask is worse than asking a source that may be back.
    final supported = sources.where((s) => s.supports(query)).toList();
    final skip = supported.every((s) => health.resting(s.id))
        ? const <TorrentSourceId>{}
        : {
            for (final s in supported)
              if (health.resting(s.id)) s.id,
          };
    final patience = this.patience();
    final hung = <TorrentSourceId>{};
    final List<TorrentSearchResult> batches;
    try {
      batches = await Future.wait(
        sources.map((source) async {
          if (!source.supports(query)) {
            return TorrentSearchResult(
              [],
              [],
              diagnostics: [
                SourceSearchDiagnostics(
                  source: source.id,
                  status: SourceSearchStatus.unsupported,
                ),
              ],
            );
          }
          if (skip.contains(source.id)) {
            return _failed(
              query,
              SourceFailure(
                source.id,
                'Skipped: not responding recently',
                searchText: query.searchText,
              ),
            );
          }
          final activity = SourceActivity();
          final exhausted = patience.exhausted(activity);
          final search = _searchSource(
            source,
            query,
            activity,
            cancelToken,
            hung,
          );
          // Given up on, it may still answer: that caches its results and
          // ends its rest early.
          search.ignore();
          return Future.any([
            search.then((result) {
              patience.finished(
                activity,
                result.failures.isEmpty ? result.releases.length : null,
              );
              return result;
            }),
            exhausted.then((_) {
              patience.finished(activity, null);
              hung.add(source.id);
              return _failed(
                query,
                SourceFailure(
                  source.id,
                  'No answer after ${activity.waiting.elapsed.inSeconds}s',
                  searchText: query.searchText,
                ),
              );
            }),
          ]);
        }),
      );
    } finally {
      patience.close();
    }
    // With no source answering, the connection is the likelier culprit.
    if (batches.any(
      (b) => b.diagnostics.any((d) => d.status == SourceSearchStatus.succeeded),
    )) {
      hung.forEach(health.unresponsive);
    }
    if (cancelToken?.isCancelled ?? false) {
      throw cancelToken!.cancelError!;
    }
    final byHash = <String, TorrentRelease>{};
    for (final release in batches.expand((b) => b.releases)) {
      final previous = byHash[release.infoHash];
      byHash[release.infoHash] = previous?.merge(release) ?? release;
    }
    final found = byHash.values.toList();
    final checked = await seederCheck?.verify(found) ?? found;
    checkCancelled();
    final releases = [...checked]
      ..sort((a, b) {
        final seedOrder = b.seeders.compareTo(a.seeders);
        return seedOrder == 0 ? a.infoHash.compareTo(b.infoHash) : seedOrder;
      });
    _log.info(
      'Searched "${query.searchText}": ${releases.length} releases from '
      '${sources.where((s) => s.supports(query)).length} sources '
      'in ${clock.elapsedMilliseconds}ms',
    );
    return TorrentSearchResult(
      releases,
      batches.expand((b) => b.failures),
      diagnostics: batches.expand((b) => b.diagnostics),
    );
  }

  /// One source's answer. Sites that are down are added to [hung].
  Future<TorrentSearchResult> _searchSource(
    TorrentSource source,
    TorrentQuery query,
    SourceActivity activity,
    CancelToken? cancelToken,
    Set<TorrentSourceId> hung,
  ) async {
    final rejected = <TorrentRejection, int>{};
    SourceFailure? failure;
    try {
      final releases = await trackActivity(
        activity,
        () => source is DiagnosticTorrentSource
            ? source.searchWithDiagnostics(
                query,
                cancelToken: cancelToken,
                onRejected: (reason) =>
                    rejected.update(reason, (n) => n + 1, ifAbsent: () => 1),
              )
            : source.search(query, cancelToken: cancelToken),
      );
      // Rejection reasons explain missing releases in field logs.
      _log.info(
        '${source.id.name}: ${releases.length} accepted'
        '${rejected.isEmpty ? '' : ', rejected ${describeRejections(rejected)}'} '
        'for "${query.searchText}"'
        '${activity.stale ? ' (stale results cached before going offline)' : ''}',
      );
      health.answered(source.id);
      return TorrentSearchResult(
        releases,
        [],
        diagnostics: [
          SourceSearchDiagnostics(
            source: source.id,
            status: SourceSearchStatus.succeeded,
            acceptedCount: releases.length,
            rejected: rejected,
            stale: activity.stale,
          ),
        ],
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (_siteDown(error)) hung.add(source.id);
      failure = SourceFailure(
        source.id,
        error.error is ResponseTooLarge
            ? '${error.error}'
            : error.response == null
            ? 'Network ${error.type.name}'
            : 'HTTP ${error.response!.statusCode}',
        searchText: query.searchText,
      );
    } on FormatException catch (error) {
      failure = SourceFailure(
        source.id,
        'Malformed source response: ${error.message}',
        searchText: query.searchText,
      );
    } on SourceException catch (error) {
      failure = SourceFailure(
        source.id,
        error.message,
        searchText: query.searchText,
      );
    } catch (error, stack) {
      // A layout change can break an adapter in unforeseen ways; it
      // must not take the other sources' results down with it.
      _log.warning('${source.id.name} adapter error', error, stack);
      failure = SourceFailure(
        source.id,
        'Unexpected ${error.runtimeType}',
        searchText: query.searchText,
      );
    }
    return _failed(query, failure);
  }

  static bool _siteDown(DioException error) => switch (error.type) {
    DioExceptionType.connectionError ||
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => true,
    _ => (error.response?.statusCode ?? 0) >= 500,
  };

  TorrentSearchResult _failed(TorrentQuery query, SourceFailure failure) {
    _log.warning(
      '${failure.source.name} failed for "${query.searchText}": '
      '${failure.message}',
    );
    return TorrentSearchResult(
      [],
      [failure],
      diagnostics: [
        SourceSearchDiagnostics(
          source: failure.source,
          status: SourceSearchStatus.failed,
          failure: failure,
        ),
      ],
    );
  }
}
