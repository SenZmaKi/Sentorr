import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'engine_support.dart';

void main() {
  test(
    'a stream\'s fetched sidecar in a shared folder stays evictable',
    () async {
      final root = await Directory.systemTemp.createTemp('sidecar-fetch-');
      final pack = await Directory('${root.path}/pack').create();
      final bytes = Uint8List.fromList(List.generate(64 * 1024, (i) => i % 7));
      await File('${pack.path}/movie.bin').writeAsBytes(bytes);
      await File('${pack.path}/movie.srt').writeAsBytes(bytes);
      final (metadata, peer, closeSeed) = await seedFile(File(pack.path));
      final engine = loopbackEngine();
      final destination = '${root.path}/downloads';
      try {
        final hash = await engine.add(
          TorrentSource.metadata(metadata),
          owner: 'viewer',
          directory: destination,
          storage: TorrentStorage.kept,
          peers: [peer],
        );
        final files = await engine.metadata(hash);
        final sidecar = files.singleWhere((f) => f.path.endsWith('.srt'));
        await engine.fetch(hash, 'viewer', {sidecar.index});
        await until(
          engine,
          hash,
          (t) => t.bytesOf(sidecar.index) == bytes.length,
        );
        final file = File('$destination/${sidecar.path}');
        // Reported complete only once written: it reads whole at once.
        expect(await file.readAsBytes(), bytes);
        final journal = StreamFiles(() => destination, hash);
        expect((await journal.paths()).keys, contains(sidecar.index));
        await engine.release(hash, 'viewer');
        expect(await engine.evictStreams(hash, destination), isTrue);
        expect(await file.exists(), isFalse);
      } finally {
        await engine.close();
        closeSeed();
        await root.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
