import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:logging/logging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../../app/services.dart';
import '../../torrents/engine.dart';
import '../../settings/notifier.dart';
import '../../shared/persistence/json_file_store.dart';
import '../../torrents/models.dart';
import '../../torrents/providers.dart';
import '../../torrents/metadata_identity.dart';
import 'reusable_torrent.dart';
import 'torrent_cache.dart';

// Callers holding the provider's cache can measure and clear it.
export 'torrent_cache.dart' show TorrentCacheClearing;

final torrentCacheProvider = Provider<TorrentCache>((ref) {
  final engine = ref.watch(torrentEngineProvider);
  final cache = TorrentCache(
    JsonFileStore(ref.watch(appPathsProvider).torrentCacheIndexFile),
    budget: () => ref.read(settingsProvider).streaming.torrentBudgetBytes,
    active: (hash) => engine.torrent(hash) != null,
    inUse: (directory) =>
        engine.torrents.any((t) => p.equals(t.savePath, directory)),
    evictShared: engine.evictStreams,
  );
  String? previous;
  // Progress arrives faster than a slow volume can be measured: run one
  // reconciliation at a time, always on the latest snapshot.
  List<TorrentSnapshot>? latest;
  var reconciling = false;
  Future<void> drain() async {
    reconciling = true;
    try {
      for (var torrents = latest; torrents != null; torrents = latest) {
        latest = null;
        try {
          await cache.reconcile(torrents);
        } on Object catch (error, stack) {
          Logger('sentorr.player.cache')
              .warning('Could not reconcile shared streams', error, stack);
        }
      }
    } finally {
      reconciling = false;
    }
  }

  final subscription = engine.states.listen((torrents) {
    final key = torrents
        .map(
          (t) =>
              '${t.infoHash}:${t.storage}:${t.savePath}:${t.owners}:${t.streams.map((s) => s.id).join(',')}:${t.fileBytes.fold<int>(0, (sum, n) => sum + n) ~/ (1024 * 1024)}',
        )
        .join('|');
    if (key == previous) return;
    previous = key;
    latest = torrents;
    if (!reconciling) unawaited(drain());
  });
  ref.onDispose(subscription.cancel);
  unawaited(cache.trim());
  ref.listen(settingsProvider.select((s) => s.streaming.torrentBudgetBytes), (
    before,
    now,
  ) {
    if (before != null && now < before) unawaited(cache.trim());
  });
  ref.onDispose(cache.close);
  return cache;
});

final torrentCacheRevisionProvider = StreamProvider<int>(
  (ref) => ref.watch(torrentCacheProvider).changes,
);

/// The app wires its cache catalog into device sharing. Lightweight hosts can
/// share only their download library.
final cachedStreamLibraryProvider =
    Provider<({Future<List<CachedTorrent>> Function() list, int revision})>(
      (ref) => (list: () async => const [], revision: 0),
    );

/// Where torrents are saved: the viewer's folder or the app's own.
final torrentDirectoryProvider = Provider<String>(
  (ref) =>
      ref.watch(settingsProvider.select((s) => s.streaming.torrentDirectory)) ??
      ref.watch(appPathsProvider).streamCacheDirectory.path,
);

/// Every folder kept torrents may be in: the current one and the app's own.
final torrentRootsProvider = Provider<List<String>>(
  (ref) => {
    ref.watch(torrentDirectoryProvider),
    ref.watch(appPathsProvider).streamCacheDirectory.path,
  }.toList(),
);

/// Disk used by kept torrents and sessions' leftovers.
final keptTorrentsSizeProvider = FutureProvider.autoDispose<int>((ref) {
  ref.watch(torrentCacheRevisionProvider);
  return ref.watch(torrentCacheProvider).size(ref.watch(torrentRootsProvider));
});

/// Engine settings for a session streaming [release], keeping its files
/// when watched torrents have a budget. A [prepared] session only reserves
/// its folder; [claimPreparedConfig] marks it watched once it plays, so an
/// unwatched preparation never evicts what the viewer kept.
Future<TorrentStreamConfig> sessionConfigFor(
  Ref ref,
  TorrentRelease release, {
  bool prepared = false,
}) async {
  final s = ref.read(settingsProvider).streaming;
  final cache = ref.read(torrentCacheProvider);
  final shared = await cache.sharedDirectoryFor(release.infoHash);
  final existing = await cache.directoryFor(release.infoHash);
  final String root =
      shared ??
      (existing == null
          ? ref.read(torrentDirectoryProvider)
          : p.dirname(existing));
  final retained = shared != null
      ? '.'
      : prepared
      ? await cache.reserve(root, release.infoHash)
      : await cache.use(root, release.infoHash);
  return TorrentStreamConfig(
    cacheDirectory: root,
    // Small urgent read window while media duration is still being discovered.
    // The playback-position window independently drives disk prefetch.
    readAheadBytes: 2 * 1024 * 1024,
    downloadAheadMinutes: s.limitDownloadAhead ? s.downloadAheadMinutes : 0,
    // File reads use the OS cache; MediaKit owns playback packet caching.
    pieceCacheBytes: 0,
    metadataTimeout: Duration(seconds: s.metadataTimeoutSeconds),
    pieceTimeout: Duration(seconds: s.pieceTimeoutSeconds),
    retainedDirectory: retained,
    retainedStorage: shared != null
        ? TorrentStorage.kept
        : TorrentStorage.cached,
  );
}

/// Records a prepared session's kept torrent once playback takes it.
Future<void> claimPreparedConfig(
  Ref ref,
  TorrentRelease release,
  TorrentStreamConfig config,
) async {
  if (config.retainedStorage != TorrentStorage.cached ||
      config.retainedDirectory == null) {
    return;
  }
  await ref
      .read(torrentCacheProvider)
      .use(config.cacheDirectory, release.infoHash);
}

/// Metadata saved with retained streams avoids another provider request.
Future<Uint8List> streamMetadataFor(
  Ref ref,
  TorrentRelease release,
  CancelToken cancel,
) async {
  final directory = await ref
      .read(torrentCacheProvider)
      .directoryFor(release.infoHash);
  if (directory != null) {
    final file = cachedTorrentMetadata(directory, hash: release.infoHash);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      try {
        validateMetadataIdentity(bytes, release.infoHash);
        if (cancel.isCancelled) throw cancel.cancelError!;
        return bytes;
      } on FormatException catch (error) {
        // Old or damaged metadata falls back to the normal verified fetch.
        Logger('sentorr.player.cache').info(
          'Kept metadata for ${release.infoHash} unusable, refetching: $error',
        );
      }
    }
  }
  return ref.read(torrentMetadataProvider).fetch(release, cancel);
}
