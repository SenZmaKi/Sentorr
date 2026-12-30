import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../following/latest_episode.dart';
import '../imdb/models.dart';
import '../imdb/repository.dart';
import '../player/models.dart';
import '../shared/errors/error_reports.dart';
import '../titles/episodes.dart';
import '../torrents/resolution_models.dart';
import '../ui/shared/title_format.dart';
import 'planner.dart';
import 'planning_cancel.dart';

final _log = Logger('sentorr.library.season');

/// Downloads asked for together that could not be queued, by their item: a
/// season's episodes, or [movies].
class SeasonDownloadException implements Exception {
  const SeasonDownloadException(this.failed, this.total, {this.movies = false});
  final Map<PlaybackItem, Object> failed;
  final int total;
  final bool movies;

  @override
  String toString() => failed.length == total
      ? (failed.values.first is DownloadPlanException
            ? '${failed.values.first}'
            : "Couldn't find torrents for "
                  "${movies ? 'these movies' : 'this season'}.")
      : "${failed.length} of $total ${movies ? 'movies' : 'episodes'} "
            "couldn't be downloaded.";
}

/// An episode and the torrent chosen for it.
typedef SeasonPick = ({PlaybackItem item, TorrentCandidate torrent});

/// Seasons whose chosen torrents are being queued now.
final seasonDownloadsProvider =
    NotifierProvider<SeasonDownloads, Set<SeasonKey>>(SeasonDownloads.new);

/// Picks confirmed together, and whoever waits on them.
class _Batch {
  _Batch(this.picks);
  final List<SeasonPick> picks;
  final done = Completer<List<PlaybackItem>>();
}

/// Queues a season's reviewed episodes one at a time, each from the torrent
/// chosen for it. Picks confirmed while the season is still being queued
/// join the end of it.
class SeasonDownloads extends Notifier<Set<SeasonKey>> {
  final _series = <SeasonKey, ImdbTitle>{};
  ImdbTitle? seriesFor(SeasonKey key) => _series[key];

  final _cancellations = <SeasonKey, CancelToken>{};
  final _batches = <SeasonKey, List<_Batch>>{};

  void cancel(String seriesId, int season) {
    _cancellations[(seriesId, season)]?.cancel('Season cancelled');
  }

  @override
  Set<SeasonKey> build() {
    ref.onDispose(() {
      for (final cancel in _cancellations.values) {
        cancel.cancel('Season downloads disposed');
      }
    });
    return const {};
  }

  /// Completes with the picks' items actually queued: none when cancelled.
  /// Throws [SeasonDownloadException] when some could not be.
  Future<List<PlaybackItem>> queue(
    ImdbTitle series,
    int season,
    List<SeasonPick> picks,
  ) {
    final key = (series.id, season);
    if (picks.isEmpty) return Future.value(const []);
    final batch = _Batch(picks);
    if (_batches[key] case final waiting?) {
      _log.info(
        'Queueing ${picks.length} more episodes of ${series.title} '
        'S$season after those already being queued',
      );
      waiting.add(batch);
      return batch.done.future;
    }
    _batches[key] = [batch];
    unawaited(_run(series, season));
    return batch.done.future;
  }

  Future<void> _run(ImdbTitle series, int season) async {
    final key = (series.id, season);
    final cancel = CancelToken();
    _cancellations[key] = cancel;
    _series[key] = series;
    state = {...state, key};
    final batches = _batches[key]!;
    try {
      final planner = ref.read(downloadPlannerProvider);
      while (batches.isNotEmpty) {
        final batch = batches.first;
        _log.info(
          'Queueing ${batch.picks.length} episodes of ${series.title} '
          'S$season',
        );
        final queued = <PlaybackItem>[];
        final failed = <PlaybackItem, Object>{};
        for (final pick in batch.picks) {
          if (!ref.mounted || cancel.isCancelled) break;
          try {
            final torrent = await whilePlanning(
              queuePick(planner, pick, cancel: cancel),
              cancel,
            );
            // Null: already downloaded or on its way, not queued by this.
            if (torrent != null) queued.add(pick.item);
          } catch (error) {
            if (cancel.isCancelled) break;
            _log.info('Could not queue ${pick.item}: $error');
            failed[pick.item] = error;
          }
        }
        batches.removeAt(0);
        if (!ref.mounted || cancel.isCancelled) {
          batch.done.complete(const []);
          continue;
        }
        if (failed.isNotEmpty) {
          batch.done.completeError(
            SeasonDownloadException(failed, batch.picks.length),
          );
        } else {
          batch.done.complete(queued);
        }
      }
    } finally {
      _batches.remove(key);
      _cancellations.remove(key);
      _series.remove(key);
      if (ref.mounted) state = {...state}..remove(key);
    }
  }
}

/// Queues [pick]'s item from its torrent. A season pack that turns out to
/// lack the episode falls back to the episode's own best torrent: the
/// planner searches once for that, so this never searches again. The viewer
/// is told when another torrent than the one they saw is downloading.
Future<TorrentCandidate?> queuePick(
  DownloadPlanner planner,
  SeasonPick pick, {
  CancelToken? cancel,
}) async {
  final queued = await planner.download(
    pick.item,
    torrent: pick.torrent,
    cancel: cancel,
  );
  final asked = pick.torrent.release;
  if (queued != null && queued.release.infoHash != asked.infoHash) {
    ErrorReports.report(
      '${pick.item.label} is downloading from another torrent',
      '${asked.name} could not be used, so ${queued.release.name} '
          '(${sizeLabel(queued.release.sizeBytes)}) is instead.',
    );
  }
  return queued;
}

/// Aired episodes of [series]' [season], in air order. An episode IMDb
/// lists without a date counts as aired once a later one has: old seasons
/// often lack some dates, and skipping them would leave gaps.
Future<List<PlaybackItem>> airedEpisodes(
  ImdbRepository imdb,
  ImdbTitle series,
  int season, {
  CancelToken? cancel,
}) async {
  final today = DateTime.now();
  final listed = <ImdbEpisode>[];
  String? cursor;
  do {
    final page = await whilePlanning(
      imdb.getEpisodes(series.id, season, limit: 50, cursor: cursor),
      cancel,
    );
    listed.addAll(page.items.where((e) => e.episodeNumber != null));
    cursor = page.nextCursor;
  } while (cursor != null);
  bool aired(ImdbEpisode e) {
    final date = airDate(e.releaseDate);
    return date != null && !date.isAfter(today);
  }

  final lastAired = listed
      .where(aired)
      .map((e) => e.episodeNumber!)
      .fold<int?>(null, (last, n) => last == null || n > last ? n : last);
  final undated = [
    for (final e in listed)
      if (airDate(e.releaseDate) == null) e.episodeNumber!,
  ];
  if (undated.isNotEmpty) {
    final counted = undated.where((n) => lastAired != null && n < lastAired);
    _log.info(
      '${series.title} S$season lists episodes $undated without air dates; '
      '${counted.isEmpty ? 'none' : counted.join(', ')} counted as aired '
      'since later ones have',
    );
  }
  return [
    for (final e in listed)
      if (aired(e) ||
          (airDate(e.releaseDate) == null &&
              lastAired != null &&
              e.episodeNumber! < lastAired))
        PlaybackItem.episode(series, e, season: season),
  ];
}
