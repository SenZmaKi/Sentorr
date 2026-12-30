import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import 'models.dart';
import 'diagnostics.dart';
import 'parsing.dart';
import 'repository.dart';
import 'resolution_models.dart';

final _log = Logger('sentorr.torrents');

/// Resolves video search intent to ranked releases; does not start transfers.
/// Source adapters own identity validation, including provider-attested IMDb IDs.
class TorrentResolver {
  TorrentResolver(this.repository);
  final TorrentRepository repository;

  Future<TorrentResolution> resolve(
    TorrentQuery query, {
    TorrentPreferences? preferences,
    CancelToken? cancelToken,
  }) async {
    final prefs = preferences ?? TorrentPreferences();
    final attempts = <TorrentResolutionAttempt>[];
    final failures = <SourceFailure>[];
    var candidates = <TorrentCandidate>[];
    var allSourcesFailed = false;
    final byHash = <String, TorrentRelease>{};

    Future<void> search(
      TorrentQuery intent,
      TorrentResolutionStage stage,
    ) async {
      final result = await repository.search(intent, cancelToken: cancelToken);
      final rejected = <TorrentRejection, int>{};
      final releases = result.releases.where((release) {
        if (release.isPack &&
            !prefs.allowSeasonPackFallback &&
            !prefs.includeBatchCandidates) {
          rejected.update(
            TorrentRejection.batchDisabled,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
          return false;
        }
        return true;
      });
      candidates = rank(
        releases,
        prefs,
        onRejected: (reason) =>
            rejected.update(reason, (n) => n + 1, ifAbsent: () => 1),
      );
      for (final candidate in candidates) {
        final release = candidate.release;
        final key = release.infoHash.toLowerCase();
        final previous = byHash[key];
        byHash[key] = previous?.merge(release) ?? release;
      }
      failures.addAll(result.failures);
      if (rejected.isNotEmpty) {
        _log.info(
          '${stage.name} "${intent.searchText}": ${candidates.length} '
          'eligible, preferences rejected ${describeRejections(rejected)}',
        );
      }
      attempts.add(
        TorrentResolutionAttempt(
          query: intent,
          stage: stage,
          releaseCount: result.releases.length,
          eligibleCount: candidates.length,
          failures: result.failures,
          sources: result.diagnostics,
          preferenceRejections: rejected,
        ),
      );
      final supported = repository.sources
          .where((s) => s.supports(intent))
          .length;
      allSourcesFailed = supported == 0 || result.failures.length == supported;
    }

    Future<void> searchVariants(
      TorrentQuery intent,
      TorrentResolutionStage stage,
    ) async {
      await search(intent, stage);
      if (!prefs.allowAlternateSearchFallback || !intent.isSeries) return;
      final seen = {intent.searchText};
      for (final style in TorrentSearchStyle.values) {
        if (candidates.isNotEmpty || allSourcesFailed) break;
        final variant = intent.withSearchStyle(style);
        if (!seen.add(variant.searchText)) continue;
        await search(
          variant,
          stage == TorrentResolutionStage.seasonPack ||
                  stage == TorrentResolutionStage.seriesPack
              ? stage
              : TorrentResolutionStage.alternate,
        );
      }
    }

    await searchVariants(query, TorrentResolutionStage.primary);
    final searchBatches =
        prefs.includeBatchCandidates ||
        (candidates.isEmpty && prefs.allowSeasonPackFallback);
    if (searchBatches && !allSourcesFailed && query.episode != null) {
      await searchVariants(
        TorrentQuery(
          title: query.title,
          imdbId: query.imdbId,
          year: query.year,
          season: query.season,
          languages: query.languages,
          genres: query.genres,
          seriesEnded: query.seriesEnded,
        ),
        TorrentResolutionStage.seasonPack,
      );
      if (prefs.includeBatchCandidates &&
          query.seriesEnded &&
          !allSourcesFailed) {
        await searchVariants(
          TorrentQuery(
            title: query.title,
            imdbId: query.imdbId,
            year: query.year,
            season: query.season,
            languages: query.languages,
            genres: query.genres,
            seriesEnded: true,
            searchSeriesPacks: true,
          ),
          TorrentResolutionStage.seriesPack,
        );
      }
    }
    if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    final ranked = rank(byHash.values, prefs);
    final best = ranked.firstOrNull?.release;
    _log.info(
      'Resolved "${query.searchText}": ${ranked.length} candidates from '
      '${attempts.length} searches'
      '${failures.isEmpty ? '' : ', ${failures.length} source failures'}'
      '${best == null ? '' : '; best ${best.name} '
                '(${best.resolution ?? '?'}p, ${best.seeders} seeders)'}',
    );
    return TorrentResolution(
      query: query,
      candidates: ranked,
      failures: failures,
      attempts: attempts,
    );
  }

  /// Fixed scales keep scores stable when unrelated candidates are added.
  /// Availability accounts for download size as well as swarm health.
  static List<TorrentCandidate> rank(
    Iterable<TorrentRelease> releases,
    TorrentPreferences preferences, {
    void Function(TorrentRejection)? onRejected,
  }) {
    final candidates = <TorrentCandidate>[];
    for (final release in releases) {
      final rejection = _preferenceRejection(release, preferences);
      if (rejection != null) {
        onRejected?.call(rejection);
        continue;
      }
      final quality = release.resolution == null
          ? 0.0
          : math.min(release.resolution!, preferences.preferredResolution) /
                math.max(release.resolution!, preferences.preferredResolution);
      // A larger payload needs a stronger swarm to earn the same score.
      // The base 100 keeps tiny, poorly seeded files from winning on a raw
      // seeders-per-byte ratio. Fixed scales preserve candidate independence.
      // Pack bytes describe many episodes, not the requested video. Use a
      // fixed 1 GiB comparison baseline while its episode size is unknown:
      // known smaller files earn a bonus, known larger files a penalty.
      // This is an uncertainty policy, not an estimate of the pack's files.
      final sizeGiB = release.isPack
          ? 1.0
          : release.sizeBytes / (1024 * 1024 * 1024);
      final availability =
          release.seeders / (release.seeders + 100.0 * (1 + sizeGiB));
      final size = 1 / (1 + sizeGiB / 4);
      candidates.add(
        TorrentCandidate(
          release: release,
          score: .55 * quality + .40 * availability + .05 * size,
          qualityScore: quality,
          availabilityScore: availability,
          sizeScore: size,
          requiresFileSelection: release.isPack,
        ),
      );
    }
    candidates.sort((a, b) {
      final unknown = a.release.languageUnknown;
      if (unknown != b.release.languageUnknown) return unknown ? 1 : -1;
      final score = b.score.compareTo(a.score);
      if (score != 0) return score;
      final seeds = b.release.seeders.compareTo(a.release.seeders);
      if (seeds != 0) return seeds;
      return a.release.infoHash.compareTo(b.release.infoHash);
    });
    return List.unmodifiable(candidates);
  }

  static TorrentRejection? _preferenceRejection(
    TorrentRelease release,
    TorrentPreferences prefs,
  ) {
    if (release.sizeBytes <= 0 ||
        (release.resolution != null && release.resolution! <= 0)) {
      return TorrentRejection.invalidMetadata;
    }
    if (infoHash(release.infoHash) == null ||
        magnetHash(release.magnet) != infoHash(release.infoHash)) {
      return TorrentRejection.invalidMagnet;
    }
    if (release.seeders < prefs.minimumSeeders) {
      return TorrentRejection.insufficientSeeders;
    }
    if (prefs.maximumSizeBytes != null &&
        release.sizeBytes > prefs.maximumSizeBytes!) {
      return TorrentRejection.sizeLimit;
    }
    if (release.resolution == null && !prefs.allowUnknownResolution) {
      return TorrentRejection.unknownResolution;
    }
    if (!prefs.allowResolutionFallback &&
        release.resolution != prefs.preferredResolution) {
      return TorrentRejection.resolutionMismatch;
    }
    return null;
  }
}
