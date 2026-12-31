import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../collections/models.dart';
import '../collections/providers.dart';
import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../imdb/models.dart';
import '../player/models.dart';
import '../player/queue_builder.dart';
import '../player/stream/offline_source.dart';
import '../player/stream/torrent_file_key.dart';
import '../torrents/resolution_models.dart';
import 'models.dart';
import 'download_transfer.dart';
import 'notifier.dart';

final _log = Logger('sentorr.library.playback');

/// Library files already reported missing, so lookups repeated by builds
/// and prefetch log each once.
final _missing = <String>{};

/// Where else a download may be, e.g. on a paired device; none unless the
/// app provides it.
final peerSourceProvider = Provider<OfflineLookup>(
  (ref) =>
      (_) => null,
);

/// Supplied by the app so launch and queued playback verify remote offers.
final peerPlaybackProvider = Provider<PeerLookup>(
  (ref) => (item, excluded) async {
    final source = ref.read(peerSourceProvider)(item);
    return source is PeerFile && !excluded.contains(source.url) ? source : null;
  },
);

/// The app supplies its retained stream cache alongside the download library.
final cachedPlaybackProvider =
    Provider<Future<OfflineSource?> Function(PlaybackItem)>(
      (ref) =>
          (_) async => null,
    );

/// [item]'s download for the player: its file once finished, its torrent
/// while downloading, else a paired device's copy; null when there is none
/// to use.
OfflineSource? offlineSourceFor(Ref ref, PlaybackItem item) {
  final entry = ref.read(libraryProvider.notifier).entry(item.id);
  if (entry == null) return ref.read(peerSourceProvider)(item);
  final download = ref
      .read(downloadsProvider)
      .value
      ?.where((d) => d.id == entry.downloadId)
      .firstOrNull;
  final state = offlineStateOf(entry, download);
  final exists = state is Downloaded && File(entry.path).existsSync();
  if (state is Downloaded && !exists && _missing.add(entry.path)) {
    _log.warning(
      'Downloaded ${item.id} is missing at ${entry.path}; '
      'looking for it elsewhere',
    );
  }
  return switch (state) {
    Downloaded() when exists => LocalFile(
      entry.path,
      fileKey: torrentFileKey(entry.infoHash, entry.fileIndex),
      transfers: download == null
          ? null
          : downloadTransfers(
              ref.read(downloadQueueProvider),
              entry.downloadId,
              entry.fileIndex,
            ),
    ),
    Downloading() => DownloadTorrent(
      TorrentCandidate(
        release: entry.release,
        score: 0,
        qualityScore: 0,
        availabilityScore: 0,
        sizeScore: 0,
        requiresFileSelection: false,
      ),
      entry.fileIndex,
    ),
    _ => ref.read(peerSourceProvider)(item),
  };
}

/// Where [item]'s finished download should be when its file is gone, e.g.
/// moved or on an unplugged drive; null when it is there or not finished.
MissingFile? missingDownloadFor(Ref ref, PlaybackItem item) {
  final entry = ref.read(libraryProvider.notifier).entry(item.id);
  if (entry == null) return null;
  final download = ref
      .read(downloadsProvider)
      .value
      ?.where((d) => d.id == entry.downloadId)
      .firstOrNull;
  final finished = download?.hasFinishedDownloading ?? true;
  return finished && !File(entry.path).existsSync()
      ? MissingFile(entry.path)
      : null;
}

/// The episodes of [request]'s series that are downloaded, in air order, on
/// the requested episode or the requested season's first; for a movie, it
/// among the downloaded films of its collection. The queue to play when
/// the full one cannot be fetched, e.g. offline. Null when nothing more is
/// downloaded.
PlayQueue? downloadedQueue(Ref ref, PlayRequest request) {
  switch (request) {
    case PlayEpisode(:final series, :final episode, :final season):
      final current = PlaybackItem.episode(series, episode, season: season);
      final items = _downloadedEpisodes(ref, series.id);
      if (items.isEmpty) return null;
      if (!items.any((i) => i.id == current.id)) {
        items
          ..add(current)
          ..sort(_airOrder);
      }
      return PlayQueue(
        items: items,
        index: items.indexWhere((i) => i.id == current.id),
        kind: QueueKind.episodes,
      );
    case PlayTitle(:final title, :final season)
        when title.canHaveEpisodes == true:
      final items = _downloadedEpisodes(ref, title.id);
      if (items.isEmpty) return null;
      final start = season == null
          ? 0
          : items.indexWhere((i) => (i.season ?? 0) >= season);
      return PlayQueue(
        items: items,
        index: start < 0 ? 0 : start,
        kind: QueueKind.episodes,
      );
    case PlayTitle(:final title):
      final collection = _downloadedCollection(ref, title);
      if (collection == null) return null;
      return PlayQueue(
        items: [for (final t in collection.titles) PlaybackItem(title: t)],
        index: collection.titles.indexWhere((t) => t.id == title.id),
        kind: QueueKind.collection,
        collection: collection,
      );
  }
}

/// [queue] followed by its series' downloaded episodes after its last, for
/// when the next season cannot be fetched; null when there are none.
PlayQueue? withDownloadedAfter(Ref ref, PlayQueue queue) {
  final last = queue.items.last;
  final series = last.series;
  if (series == null) return null;
  final more = _downloadedEpisodes(
    ref,
    series.id,
  ).where((i) => _airOrder(i, last) > 0).toList();
  return more.isEmpty ? null : queue.extended(more);
}

/// [movie] and the downloaded films of its collection; null when there are
/// no others.
MovieCollection? _downloadedCollection(Ref ref, ImdbTitle movie) {
  final places = ref.read(collectionsProvider)?.places ?? const {};
  final place = places[movie.id];
  if (place == null) return null;
  final others = _downloaded(
    ref,
    (item) => item.id != movie.id && places[item.id]?.id == place.id,
  );
  if (others.isEmpty) return null;
  final titles = [movie, for (final item in others) item.title]
    ..sort((a, b) => CollectionPlace.compare(places[a.id]!, places[b.id]!));
  return MovieCollection(
    id: place.id,
    name: place.name,
    titles: titles,
    released: {for (final t in titles) t.id},
  );
}

List<PlaybackItem> _downloadedEpisodes(Ref ref, String seriesId) =>
    _downloaded(ref, (item) => item.series?.id == seriesId)..sort(_airOrder);

/// Finished downloads that [wanted] accepts.
List<PlaybackItem> _downloaded(Ref ref, bool Function(PlaybackItem) wanted) {
  final downloads = {
    for (final d in ref.read(downloadsProvider).value ?? <DownloadItem>[])
      d.id: d,
  };
  return [
    for (final e in ref.read(libraryProvider))
      if (wanted(e.item) &&
          offlineStateOf(e, downloads[e.downloadId]) is Downloaded)
        e.item,
  ];
}

int _airOrder(PlaybackItem a, PlaybackItem b) {
  final season = (a.season ?? 0).compareTo(b.season ?? 0);
  return season != 0 ? season : (a.episode ?? 0).compareTo(b.episode ?? 0);
}
