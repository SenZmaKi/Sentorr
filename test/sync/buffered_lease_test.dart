import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/sync/buffered_media.dart';
import 'package:sentorr/sync/shared_streams.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';
import '../support/fake_torrents.dart';

/// One file of [length] bytes, streamed from [at].
class _Engine extends FakeStreamingEngine {
  _Engine(this.at, this.length);
  final Uri at;
  final int length;

  @override
  Future<List<TorrentStreamFile>> metadata(
    String infoHash, {
    Duration? timeout,
  }) async => [
    TorrentStreamFile(
      index: 0,
      path: 'video.mkv',
      length: length,
      isPadFile: false,
    ),
  ];

  @override
  Future<TorrentEngineStream> stream(
    String hash,
    String owner,
    int index, {
    StreamOptions? options,
  }) async => TorrentEngineStream(1, at);
}

void main() {
  test('a newly offered file of the same torrent gets its own lease', () async {
    final release = fakeRelease(1);
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      request.response.contentLength = 2;
      request.response.add([1, 2]);
      await request.response.close();
    });
    final at = Uri.http('127.0.0.1:${upstream.port}', '/1');
    final item = PlaybackItem(
      title: ImdbTitle(id: 'tt1', title: 'Film'),
    );
    Future<SharedStream> shared(int length) async {
      final session = TorrentStreamSession(
        engine: _Engine(at, length),
        config: TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
      );
      final files = await session.open(TorrentSource.magnet(release.magnet));
      return SharedStream(
        item,
        TorrentCandidate(
          release: release,
          score: 1,
          qualityScore: 1,
          availabilityScore: 1,
          sizeScore: 1,
          requiresFileSelection: false,
        ),
        session,
        await session.prepareFile(files.single.index),
      );
    }

    var current = await shared(1000);
    final media = BufferedMedia((_) => current);
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    host.listen((request) => media.serve(request, 'tt1'));
    final client = HttpClient();
    Future<int> get() async {
      final request = await client.get('127.0.0.1', host.port, '/');
      request.headers
        ..set('x-sentorr-torrent', release.infoHash)
        ..set(HttpHeaders.ifMatchHeader, '"${current.offer.bufferedVersion}"');
      final response = await request.close();
      await response.drain<void>();
      return response.statusCode;
    }

    try {
      expect(await get(), HttpStatus.ok);
      current = await shared(2000);
      expect(await get(), HttpStatus.ok);
    } finally {
      client.close(force: true);
      await media.close();
      await host.close(force: true);
      await upstream.close(force: true);
    }
  });
}
