import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../shared/net/response_size_limit.dart';
import '../imdb/repository.dart';
import 'anime/adapter.dart';
import 'models.dart';
import 'diagnostics.dart';
import 'sources/bitsearch.dart';
import 'sources/nyaa.dart';
import 'sources/pirate_bay.dart';
import 'sources/source.dart';
import 'sources/yts.dart';

final _log = Logger('sentorr.torrents');

class TorrentRepository {
  TorrentRepository(Iterable<TorrentSource> sources, {this.beforeSearch})
    : sources = List.unmodifiable(sources) {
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
    final batches = await Future.wait(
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
        final rejected = <TorrentRejection, int>{};
        final freshness = SourceFreshness();
        SourceFailure? failure;
        try {
          final releases = await trackFreshness(
            freshness,
            () => source is DiagnosticTorrentSource
                ? source.searchWithDiagnostics(
                    query,
                    cancelToken: cancelToken,
                    onRejected: (reason) => rejected.update(
                      reason,
                      (n) => n + 1,
                      ifAbsent: () => 1,
                    ),
                  )
                : source.search(query, cancelToken: cancelToken),
          );
          // Rejection reasons explain missing releases in field logs.
          _log.info(
            '${source.id.name}: ${releases.length} accepted'
            '${rejected.isEmpty ? '' : ', rejected ${describeRejections(rejected)}'} '
            'for "${query.searchText}"'
            '${freshness.stale ? ' (stale results cached before going offline)' : ''}',
          );
          return TorrentSearchResult(
            releases,
            [],
            diagnostics: [
              SourceSearchDiagnostics(
                source: source.id,
                status: SourceSearchStatus.succeeded,
                acceptedCount: releases.length,
                rejected: rejected,
                stale: freshness.stale,
              ),
            ],
          );
        } on DioException catch (error) {
          if (CancelToken.isCancel(error)) rethrow;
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
        _log.warning(
          '${source.id.name} failed for "${query.searchText}": '
          '${failure.message}',
        );
        return TorrentSearchResult(
          [],
          [failure],
          diagnostics: [
            SourceSearchDiagnostics(
              source: source.id,
              status: SourceSearchStatus.failed,
              failure: failure,
            ),
          ],
        );
      }),
    );
    if (cancelToken?.isCancelled ?? false) {
      throw cancelToken!.cancelError!;
    }
    final byHash = <String, TorrentRelease>{};
    for (final release in batches.expand((b) => b.releases)) {
      final previous = byHash[release.infoHash];
      byHash[release.infoHash] = previous?.merge(release) ?? release;
    }
    final releases = byHash.values.toList()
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
}
