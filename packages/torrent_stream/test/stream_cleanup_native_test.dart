import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'engine_support.dart';

void main() {
  test(
    'promoted season pack retains streamed siblings until explicit cache eviction',
    () async {
      final root = await Directory.systemTemp.createTemp('stream-cleanup-');
      final pack = await Directory('${root.path}/pack').create();
      final bytes = Uint8List.fromList(
        List.generate(256 * 1024, (i) => i % 251),
      );
      for (final episode in [5, 6, 7]) {
        await File('${pack.path}/episode$episode.bin').writeAsBytes(bytes);
      }
      final (metadata, peer, closeSeed) = await seedFile(File(pack.path));
      final engine = loopbackEngine();
      final client = HttpClient();
      final destination = '${root.path}/downloads';
      try {
        final hash = await engine.add(
          TorrentSource.metadata(metadata),
          owner: 'viewer',
          directory: '${root.path}/cache',
          storage: TorrentStorage.cached,
          peers: [peer],
        );
        final files = await engine.metadata(hash);
        final saved = files.singleWhere((f) => f.path.endsWith('episode5.bin'));
        final before = files.singleWhere(
          (f) => f.path.endsWith('episode6.bin'),
        );
        final after = files.singleWhere((f) => f.path.endsWith('episode7.bin'));
        Future<void> watch(int index) async {
          final stream = await engine.stream(
            hash,
            'viewer',
            index,
            options: StreamOptions(prepareContainer: false, indexMedia: false),
          );
          final request = await client.getUrl(stream.uri);
          final response = await request.close();
          final result = await response.fold<List<int>>(
            [],
            (a, b) => a..addAll(b),
          );
          expect(result, bytes);
          await engine.closeStream(stream.id);
        }

        await watch(before.index);
        await engine.add(
          TorrentSource.metadata(metadata),
          owner: 'download',
          directory: destination,
          storage: TorrentStorage.kept,
        );
        await engine.want(hash, 'download', {saved.index});
        await until(
          engine,
          hash,
          (t) => t.bytesOf(saved.index) == bytes.length,
        );
        await engine.setPaused(hash, 'download', true);
        await watch(after.index);
        await watch(saved.index);
        await engine.release(hash, 'download');
        final extra = File('$destination/${after.path}');
        expect(await extra.exists(), isTrue);
        // Moving already-kept storage must not reclassify a saved file
        // just because its download owner has finished.
        await engine.move(hash, destination);
        expect(await engine.evictStreams(hash, destination), isFalse);
        await engine.release(hash, 'viewer');
        expect(await File('$destination/${saved.path}').readAsBytes(), bytes);
        expect(await File('$destination/${before.path}').exists(), isTrue);
        expect(await extra.exists(), isTrue);
        expect(await engine.evictStreams(hash, destination), isTrue);
        expect(await File('$destination/${before.path}').exists(), isFalse);
        expect(await extra.exists(), isFalse);
        expect(await File('$destination/.$hash.resume').exists(), isFalse);
        await engine.add(
          TorrentSource.metadata(metadata),
          owner: 'viewer',
          directory: destination,
          storage: TorrentStorage.kept,
          peers: [peer],
        );
        await engine.metadata(hash);
        await watch(after.index);
        await engine.release(hash, 'viewer');
        expect(await extra.exists(), isTrue);
        expect(await engine.evictStreams(hash, destination), isTrue);
        expect(await extra.exists(), isFalse);
        expect(await File('$destination/${saved.path}').exists(), isTrue);
      } finally {
        client.close(force: true);
        await engine.close();
        closeSeed();
        await root.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
