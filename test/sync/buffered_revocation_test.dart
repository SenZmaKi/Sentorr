import 'dart:async';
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

/// Streams from [at], the stand-in for the engine's verified byte server.
class _Engine extends FakeStreamingEngine {
  _Engine(this.at);
  final Uri at;
  @override
  Future<TorrentEngineStream> stream(
    String hash,
    String owner,
    int index, {
    StreamOptions? options,
  }) async => TorrentEngineStream(1, at);
}

void main() {
  late HttpServer upstream, host;
  late BufferedMedia media;
  late Completer<void> gate;
  var allowed = true;
  final release = fakeRelease(1);

  setUp(() async {
    allowed = true;
    gate = Completer<void>();
    upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write('HTTP/1.1 200 OK\r\ncontent-length: 4\r\n\r\n');
      socket.add([1, 2]);
      await socket.flush();
      await gate.future;
      allowed = false;
      socket.add([3, 4]);
      await socket.flush();
      await socket.close();
    });
    final session = TorrentStreamSession(
      engine: _Engine(Uri.http('127.0.0.1:${upstream.port}', '/1')),
      config: TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
    );
    final files = await session.open(TorrentSource.magnet(release.magnet));
    final stream = await session.prepareFile(files.single.index);
    final source = SharedStream(
      PlaybackItem(
        title: ImdbTitle(id: 'tt1', title: 'Film'),
      ),
      TorrentCandidate(
        release: release,
        score: 1,
        qualityScore: 1,
        availabilityScore: 1,
        sizeScore: 1,
        requiresFileSelection: false,
      ),
      session,
      stream,
    );
    media = BufferedMedia((_) => null, restore: (_, _) async => source);
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    host.listen((request) async {
      try {
        await media.serve(request, 'tt1', authorized: () => allowed);
      } catch (_) {
        // As the sync server answers refusals; a started response stays.
        try {
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close();
        } catch (_) {}
      }
    });
  });

  tearDown(() async {
    if (!gate.isCompleted) gate.complete();
    await media.close();
    await host.close(force: true);
    await upstream.close(force: true);
  });

  Future<HttpClientResponse> get() async {
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final request = await client.get('127.0.0.1', host.port, '/');
    request.headers.set('x-sentorr-torrent', release.infoHash);
    return request.close();
  }

  test('a device unpaired before the relay starts is refused', () async {
    allowed = false;
    final response = await get();
    expect(response.statusCode, HttpStatus.forbidden);
    await response.drain<void>();
  });

  test('unpairing mid-stream cuts the relay off', () async {
    final pending = get();
    // The source unpairs once the first bytes have been relayed.
    Future<void>.delayed(const Duration(milliseconds: 100), gate.complete);
    final response = await pending;
    expect(response.statusCode, HttpStatus.ok);
    final received = <int>[];
    await response
        .listen(received.addAll)
        .asFuture<void>()
        .catchError((Object _) {})
        .timeout(const Duration(seconds: 5));
    expect(received, isNot(contains(3)));
  });
}
