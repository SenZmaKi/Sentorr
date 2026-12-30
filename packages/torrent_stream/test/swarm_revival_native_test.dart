import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'engine_support.dart';

/// The only seeder hangs up on a peer that wants nothing, as real clients
/// do, and is reached before a file is chosen.
void main() {
  for (final given in [false, true]) {
    test('a lone seeder met before a file was chosen is reached again '
        '${given ? 'when given directly' : 'through its tracker'}', () async {
      final root = await Directory.systemTemp.createTemp('revival-');
      final file = await File('${root.path}/movie.bin').writeAsBytes(
        Uint8List.fromList(List.generate(512 * 1024, (i) => i % 251)),
      );
      final (metadata, peer, closeSeed) = await seedFile(
        file,
        closeRedundant: true,
      );
      final tracker = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      tracker.listen((request) async {
        request.response.add([
          ...ascii.encode('d8:intervali1800e5:peers6:'),
          127, 0, 0, 1, peer.port >> 8, peer.port & 255, //
          101,
        ]);
        await request.response.close();
      });
      final engine = loopbackEngine();
      try {
        final hash = await engine.add(
          TorrentSource.metadata(
            metadata,
            trackers: [
              if (!given)
                Uri.parse('http://127.0.0.1:${tracker.port}/announce'),
            ],
          ),
          owner: 'viewer',
          directory: '${root.path}/cache',
          peers: [if (given) peer],
        );
        final files = await engine.metadata(hash);
        await engine.want(hash, 'viewer', {files.single.index});
        await until(
          engine,
          hash,
          (t) => t.bytesOf(0) == 512 * 1024,
          timeout: const Duration(seconds: 15),
        );
      } finally {
        await engine.close();
        closeSeed();
        await tracker.close(force: true);
        await root.delete(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 1)));
  }
}
