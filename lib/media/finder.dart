import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../library/playback.dart';
import '../library/stream_download.dart';
import '../player/models.dart';
import '../player/stream/offline_source.dart';
import '../player/torrent_search.dart';
import '../sync/copies.dart';
import '../sync/copy_offer.dart';
import '../torrents/resolution_models.dart';
import 'source_lookup.dart';

final _log = Logger('sentorr.media.finder');
final mediaFinderProvider = Provider<MediaFinder>((ref) {
  final finder = MediaFinder(ref);
  ref.onDispose(finder.close);
  return finder;
});

/// The app supplies a bounded refresh of nearby paired devices. Tests and
/// offline hosts can use the last known library without network discovery.
final peerDownloadLookupProvider =
    Provider<Future<CopyOffer?> Function(PlaybackItem)>(
      (ref) => (item) async {
        final offer = ref
            .read(peerCopiesProvider)
            .offer((i) => i.id == item.id);
        return offer.isEmpty ? null : offer;
      },
    );

typedef PlaybackSources = SourceLookup<OfflineSource, PeerFile>;
typedef DownloadSources = SourceLookup<StreamDownloadOffer, CopyOffer>;

/// The same discovery order for streaming and saving. Each intent adapts a
/// found source to its existing player or download action.
class MediaFinder {
  MediaFinder(this._ref);
  final Ref _ref;
  final _downloads = <String, DownloadSources>{};

  void close() {
    for (final lookup in _downloads.values.toList()) {
      lookup.close();
    }
  }

  PlaybackSources playback(
    PlaybackItem item, {
    CancelToken? cancel,
    bool peers = true,
    Set<Uri> excluded = const {},
    Future<TorrentResolution> Function(CancelToken)? search,
  }) {
    // Lazy, so discovery still starts in local, peer, torrent order.
    late final peer = _optional(
      () async =>
          peers ? await _ref.read(peerPlaybackProvider)(item, excluded) : null,
    );
    late final cached = _optional(
      () => _ref.read(cachedPlaybackProvider)(item),
    );
    return SourceLookup(
      local: () => _optional(() async {
        final local = offlineSourceFor(_ref, item);
        if (local != null && local is! PeerFile) return local;
        if (await cached == null) return null;
        // A paired device's finished file beats a partial stream cache.
        if (await peer case PeerFile(buffered: false)) {
          _log.info('${item.id}: a paired device has it; skipping the cache');
          return null;
        }
        return cached;
      }),
      peer: () => peer,
      search:
          search ??
          (token) => _ref.read(torrentSearchProvider)(item, cancel: token),
      cancel: cancel,
    );
  }

  /// What plays [item], in order: its download or kept stream, a paired
  /// device's copy, then torrents. A finished download whose file is gone
  /// comes before torrents, so nothing streams in its place unasked.
  /// [search] off leaves torrents out, for a caller that already has one.
  Future<({OfflineSource? source, TorrentResolution? torrents})>
  resolvePlayback(
    PlaybackItem item,
    CancelToken cancel, {
    bool search = true,
  }) async {
    final lookup = playback(
      item,
      cancel: cancel,
      search: search ? null : (_) => Completer<TorrentResolution>().future,
    );
    try {
      final local = await lookup.local;
      if (local != null) return (source: local, torrents: null);
      final peer = await lookup.peer;
      if (peer != null) {
        _log.info('${item.id}: no local copy; playing a paired device\'s');
        return (source: peer, torrents: null);
      }
      if (missingDownloadFor(_ref, item) case final missing?) {
        _log.info('${item.id}: download missing at ${missing.path}; asking');
        return (source: missing, torrents: null);
      }
      if (!search) return (source: null, torrents: null);
      _log.info('${item.id}: no local or paired copy; searching torrents');
      return (source: null, torrents: await lookup.torrents);
    } finally {
      lookup.close();
    }
  }

  DownloadSources? download(PlaybackItem item, {bool peers = true}) {
    if (_downloads.containsKey(item.id)) return null;
    final lookup = SourceLookup<StreamDownloadOffer, CopyOffer>(
      local: () =>
          _optional(() => _ref.read(streamDownloadProvider).offer(item)),
      peer: () => _optional(
        () async =>
            peers ? await _ref.read(peerDownloadLookupProvider)(item) : null,
      ),
      search: (token) => _ref.read(torrentSearchProvider)(item, cancel: token),
      onClose: () => _downloads.remove(item.id),
    );
    _downloads[item.id] = lookup;
    return lookup;
  }

  Future<T?> _optional<T>(Future<T?> Function() lookup) async {
    try {
      return await lookup();
    } catch (error, stack) {
      _log.warning('Source unavailable', error, stack);
      return null;
    }
  }
}
