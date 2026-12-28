import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/offline_warmup.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/skip/introdb.dart';
import 'package:sentorr/skip/theintrodb.dart';

import '../support/settle_downloads.dart' show settleUntil;
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

class _Online extends OnlineNotifier {
  @override
  bool build() => true;
}

class _NoImages extends Fake implements CacheManager {}

/// Holds the first details request until the test releases it.
class _GatedImdb extends FakeImdbRepository {
  final gate = Completer<void>();
  final requested = <String>[];

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    requested.add(id);
    await gate.future;
    return super.getTitleDetails(id);
  }
}

LibraryEntry _entry(int n) => LibraryEntry(
  item: PlaybackItem(title: fakeTitle(n)),
  downloadId: 'd$n',
  release: fakeRelease(n),
  fileIndex: 0,
  path: '${Directory.systemTemp.path}/sentorr-warmup-$n.mkv',
  addedAt: DateTime(2026),
);

void main() {
  test('titles added while warming are warmed once it finishes', () async {
    final imdb = _GatedImdb();
    final requested = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final params = request.uri.queryParameters;
      final intro = {'start_ms': 1000, 'end_ms': 2000};
      final isIntroDb = request.uri.path == '/segments';
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'intro': isIntroDb ? intro : [intro],
        }),
      );
      await request.response.close();
      requested.add(
        isIntroDb ? params['imdb_id']! : 'tmdb${params['tmdb_id']}',
      );
    });
    final endpoint = 'http://127.0.0.1:${server.port}';
    final network = NetworkClient(http2: false);
    addTearDown(network.close);
    final introDb = IntroDbClient(network.dio, endpoint: endpoint);
    final theIntroDb = TheIntroDbClient(
      network.dio,
      (id, {cancelToken}) async => (
        tv: false,
        id: int.parse(id.substring(2)),
        season: null,
        episode: null,
      ),
      endpoint: endpoint,
    );
    final container = ProviderContainer(
      overrides: [
        ...libraryOverrides([_entry(1)]),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        introDbProvider.overrideWithValue(introDb),
        theIntroDbProvider.overrideWithValue(theIntroDb),
        imdbRepositoryProvider.overrideWithValue(imdb),
        onlineProvider.overrideWith(_Online.new),
        // The fake titles have no artwork, so nothing is cached.
        imageCacheProvider.overrideWithValue(_NoImages()),
      ],
    );
    addTearDown(container.dispose);
    container.read(offlineWarmupProvider);
    await settleUntil(() => imdb.requested.isNotEmpty);
    await container.read(libraryProvider.notifier).add(_entry(3));
    imdb.gate.complete();
    await settleUntil(() => imdb.requested.contains('tt3'));
    expect(imdb.requested, ['tt1', 'tt3']);
    await settleUntil(() => requested.contains('tmdb3'));
    expect(requested, ['tt1', 'tmdb1', 'tt3', 'tmdb3']);
    // The same lookups used by playback can retrieve the warmed timestamps.
    // Close the server so the shared cache is their only source.
    await server.close();
    for (final n in [1, 3]) {
      expect((await introDb.segmentsFor(_entry(n).item)).isEmpty, isFalse);
      expect((await theIntroDb.segmentsFor(_entry(n).item)).isEmpty, isFalse);
    }
  });
}
