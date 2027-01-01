import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:torrent_stream/torrent_stream.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/parked_stream.dart';
import 'package:sentorr/player/stream/reusable_torrent.dart';
import 'package:sentorr/player/stream/session_config.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';

Future<ParkedStream> partialSource(
  TorrentEngine engine,
  File fixture,
  PlaybackItem item,
  Directory root,
) async {
  final rendezvous = File('${root.parent.path}/seed.json');
  final clock = Stopwatch()..start();
  while (!rendezvous.existsSync()) {
    if (clock.elapsed > const Duration(seconds: 30)) {
      throw StateError('Seed not ready');
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  final seed = jsonDecode(await rendezvous.readAsString()) as Map;
  final metadata = await File(seed['torrent'] as String).readAsBytes();
  final hash = loadTorrentFile(seed['torrent'] as String).infohashHex;
  final session = TorrentStreamSession(
    engine: engine,
    config: TorrentStreamConfig(
      cacheDirectory: '${root.path}/partial-cache',
      readAheadBytes: 64 * 1024,
      pieceCacheBytes: 0,
      downloadAheadMinutes: 1,
    ),
  );
  final files = await session.open(
    TorrentSource.metadata(metadata),
    peers: [TorrentPeer('127.0.0.1', seed['port'] as int)],
  );
  final stream = await session.prepareFile(files.single.index);
  final magnet = Uri(
    scheme: 'magnet',
    queryParameters: {'xt': 'urn:btih:$hash', 'tr': seed['tracker'] as String},
  );
  final candidate = TorrentCandidate(
    release: TorrentRelease(
      source: TorrentSourceId.pirateBay,
      name: 'Lab partial fixture',
      infoHash: hash,
      magnet: magnet,
      torrentUrls: [Uri.parse(seed['metadata'] as String)],
      seeders: 1,
      sizeBytes: await fixture.length(),
    ),
    score: 1,
    qualityScore: 1,
    availabilityScore: 1,
    sizeScore: 1,
    requiresFileSelection: false,
  );
  return ParkedStream(
    itemId: item.id,
    candidate: candidate,
    session: session,
    stream: stream,
  );
}

/// What this device would have kept from having the torrent before: what it
/// needs to open it again, which it does not fetch from a local address.
Future<void> keepMetadata(ProviderContainer container, Directory root) async {
  final torrent = File('${root.path}/seed.torrent');
  final hash = loadTorrentFile(torrent.path).infohashHex;
  final cache = container.read(torrentCacheProvider);
  final directory = container.read(torrentDirectoryProvider);
  final folder = await cache.reserve(directory, hash);
  if (folder == null) throw StateError('Nothing is kept');
  final kept = Directory('$directory/$folder');
  await kept.create(recursive: true);
  await torrent.copy(cachedTorrentMetadata(kept.path).path);
}
