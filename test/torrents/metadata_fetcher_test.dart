import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/torrents/cancel_link.dart';
import 'package:sentorr/torrents/metadata_fetcher.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/parsing.dart';

import '../support/fake_torrents.dart';

void main() {
  late Dio dio;
  late TorrentMetadataFetcher fetcher;
  final original = fakeRelease(1);
  final release = TorrentRelease(
    source: original.source,
    name: original.name,
    infoHash: sha1.convert('de'.codeUnits).toString(),
    magnet: original.magnet,
    torrentUrls: [Uri.parse('https://provider.test/movie.torrent')],
    seeders: 1,
    sizeBytes: 100,
  );
  final requested = <Uri>[];
  late ResponseBody Function(RequestOptions) response;
  late Map<String, String> resolved;
  setUp(() {
    requested.clear();
    dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            requested.add(o.uri);
            final body = response(o);
            h.resolve(
              Response(
                requestOptions: o,
                statusCode: body.statusCode,
                headers: Headers.fromMap(body.headers),
                data: body,
              ),
            );
          },
        ),
      );
    resolved = {};
    fetcher = TorrentMetadataFetcher(
      dio,
      lookup: (host) async => [
        InternetAddress(resolved[host] ?? '93.184.216.34'),
      ],
    );
  });
  tearDown(() => dio.close(force: true));

  test(
    'downloads provider bytes without fetching unchosen torrents or magnets',
    () async {
      response = (_) => ResponseBody.fromString('d4:infodee', 200);
      expect(
        await fetcher.fetch(release, CancelToken()),
        'd4:infodee'.codeUnits,
      );
      expect(requested, release.torrentUrls);
    },
  );

  test(
    'stronger cache-only result retains provider URL and tracker hints',
    () async {
      final provider = TorrentRelease(
        source: release.source,
        name: release.name,
        infoHash: release.infoHash,
        magnet: release.magnet.replace(
          queryParameters: {
            ...release.magnet.queryParameters,
            'tr': 'https://tracker.test/announce',
          },
        ),
        torrentUrls: release.torrentUrls,
        seeders: 1,
        sizeBytes: 100,
      );
      final cache = TorrentRelease(
        source: TorrentSourceId.pirateBay,
        name: 'Stronger',
        infoHash: release.infoHash,
        magnet: release.magnet,
        torrentUrls: [torrentCacheUrl(release.infoHash)],
        seeders: 100,
        sizeBytes: 100,
      );
      final merged = provider.merge(cache);
      expect(merged.seeders, 100);
      expect(merged.trackers, [Uri.parse('https://tracker.test/announce')]);
      response = (_) => ResponseBody.fromString('d4:infodee', 200);
      await fetcher.fetch(merged, CancelToken());
      expect(requested, release.torrentUrls);
    },
  );

  test('HTML challenge falls back to HTTP cache, never a magnet', () async {
    response = (o) => ResponseBody.fromString(
      o.uri.host == 'provider.test' ? '<html>Challenge</html>' : 'd4:infodee',
      200,
    );
    await fetcher.fetch(release, CancelToken());
    expect(requested.map((u) => u.host), ['provider.test', 'itorrents.org']);
    expect(
      requested.last.path,
      '/torrent/${release.infoHash.toUpperCase()}.torrent',
    );
  });

  test('wrong hash and corrupt bencode fall back to a valid mirror', () async {
    for (final invalid in ['d4:infod1:xi1eee', 'd4:infoBADDICTe']) {
      requested.clear();
      response = (o) => ResponseBody.fromString(
        o.uri.host == 'provider.test' ? invalid : 'd4:infodee',
        200,
      );
      expect(
        await fetcher.fetch(release, CancelToken()),
        'd4:infodee'.codeUnits,
      );
      expect(requested.map((u) => u.host), ['provider.test', 'itorrents.org']);
    }
  });

  test('a body cut off mid-transfer falls back to the next mirror', () async {
    response = (o) => o.uri.host == 'provider.test'
        ? ResponseBody(
            Stream<Uint8List>.error(const HttpException('Connection closed')),
            200,
          )
        : ResponseBody.fromString('d4:infodee', 200);
    expect(await fetcher.fetch(release, CancelToken()), 'd4:infodee'.codeUnits);
    expect(requested.map((u) => u.host), ['provider.test', 'itorrents.org']);
  });

  test('limits streamed bytes without relying on Content-Length', () async {
    response = (_) => ResponseBody(
      Stream.value(Uint8List(TorrentMetadataFetcher.maxBytes + 1)..[0] = 100),
      200,
    );
    await expectLater(
      fetcher.fetch(release, CancelToken()),
      throwsA(isA<SourceException>()),
    );
    expect(requested, hasLength(2));
  });

  test('cancellation aborts the body and skips cache fallback', () async {
    final stream = StreamController<Uint8List>();
    response = (_) => ResponseBody(stream.stream, 200);
    final cancel = CancelToken();
    final pending = fetcher.fetch(release, cancel);
    final rejected = expectLater(pending, throwsA(isA<DioException>()));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    cancel.cancel('superseded');
    await rejected.timeout(const Duration(seconds: 2));
    expect(requested, hasLength(1));
    await stream.close();
  });

  test('a provider name resolving to a private address is refused', () async {
    resolved['provider.test'] = '192.168.1.10';
    response = (_) => ResponseBody.fromString('d4:infodee', 200);
    expect(await fetcher.fetch(release, CancelToken()), 'd4:infodee'.codeUnits);
    // Only the public cache mirror was contacted.
    expect(requested.map((u) => u.host), ['itorrents.org']);
  });

  test('redirects are followed only to public addresses', () async {
    resolved['internal.test'] = '10.0.0.2';
    response = (o) => switch (o.uri.host) {
      'provider.test' => ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['https://internal.test/x.torrent'],
        },
      ),
      'itorrents.org' => ResponseBody.fromString(
        '',
        301,
        headers: {
          'location': ['https://cdn.test/x.torrent'],
        },
      ),
      _ => ResponseBody.fromString('d4:infodee', 200),
    };
    expect(await fetcher.fetch(release, CancelToken()), 'd4:infodee'.codeUnits);
    expect(requested.map((u) => u.host), [
      'provider.test',
      'itorrents.org',
      'cdn.test',
    ]);
  });

  test('a detached cancel link lets go of its finished request', () async {
    final parent = CancelToken(), request = CancelToken();
    final link = linkCancel(parent)..attach(request);
    link.detach();
    parent.cancel('late');
    await Future<void>.delayed(Duration.zero);
    expect(request.isCancelled, isFalse);
  });
}
