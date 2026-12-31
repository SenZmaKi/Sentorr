import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'engine_support.dart';

void main() {
  test('retained pieces survive restart without seed', () async {
    final root = await Directory.systemTemp.createTemp('stream-restart-');
    final source = File('${root.path}/seed/video.bin');
    await source.create(recursive: true);
    final bytes = Uint8List.fromList(
      List.generate(4 * 1024 * 1024, (i) => (i * 17 + 3) % 251),
    );
    await source.writeAsBytes(bytes);
    final (metadata, peer, stopSeed) = await seedFile(source);
    var engine = loopbackEngine();
    final config = TorrentStreamConfig(
      cacheDirectory: '${root.path}/cache',
      retainedDirectory: 'retained',
      readAheadBytes: 128 * 1024,
      pieceCacheBytes: 0,
      pieceTimeout: const Duration(seconds: 3),
    );
    var session = TorrentStreamSession(engine: engine, config: config);
    final client = HttpClient();
    Future<List<int>> read(Uri uri) async {
      final request = await client.getUrl(uri);
      request.headers.set('Range', 'bytes=0-65535');
      final response = await request.close();
      expect(response.statusCode, 206);
      return response.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    }

    var seedStopped = false;
    try {
      final files = await session.open(
        TorrentSource.metadata(metadata),
        peers: [peer],
      );
      final stream = await session.prepareFile(files.single.index);
      expect(await read(stream.uri), bytes.sublist(0, 65536));
      await session.close();
      await engine.close();
      stopSeed();
      seedStopped = true;
      engine = loopbackEngine();
      session = TorrentStreamSession(engine: engine, config: config);
      final restored = await session.open(TorrentSource.metadata(metadata));
      final replay = await session.prepareFile(restored.single.index);
      final snapshot = await until(
        engine,
        engine.torrents.single.infoHash,
        (t) => t.fileBytes.single > 0,
      );
      expect(snapshot.fileBytes.single, lessThan(bytes.length));
      expect(snapshot.fileBytes.single, greaterThan(0));
      expect(snapshot.streams.single.downloadedRanges, isNotEmpty);
      expect(await read(replay.uri), bytes.sublist(0, 65536));
      expect(session.state.receivedBytes, 0);
    } finally {
      client.close(force: true);
      await session.close();
      await engine.close();
      if (!seedStopped) stopSeed();
      await root.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 45)));
}
