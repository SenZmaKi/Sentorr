import 'dart:async';

import 'package:dio/dio.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/parsing.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/torrents/source_health.dart';
import 'package:sentorr/torrents/sources/source.dart';
import 'package:test/test.dart';

TorrentRelease _release(TorrentSourceId source, int id) {
  final hash = id.toRadixString(16).padLeft(40, '0');
  return TorrentRelease(
    source: source,
    name: 'Film',
    infoHash: hash,
    magnet: magnetFor(hash, 'Film'),
    seeders: 5,
    sizeBytes: 1,
  );
}

/// Goes through the real client, so its requests count as outstanding.
class _Source implements TorrentSource {
  _Source(this.id, Dio dio, {this.requests = 1}) : client = SourceClient(dio);
  @override
  final TorrentSourceId id;
  final SourceClient client;
  final int requests;
  int searches = 0;
  @override
  bool supports(TorrentQuery query) => true;
  @override
  Future<List<TorrentRelease>> search(
    TorrentQuery query, {
    CancelToken? cancelToken,
  }) async {
    searches++;
    for (var i = 0; i < requests; i++) {
      await client.get(
        Uri.parse('https://${id.name}.example/$i'),
        cancelToken: cancelToken,
        isResult: (_) => true,
      );
    }
    return [_release(id, id.index + 1)];
  }
}

void main() {
  late Dio dio;
  late Map<String, FutureOr<int> Function()> hosts;
  final query = TorrentQuery(title: 'Film');
  setUp(() {
    hosts = {};
    dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) async {
            final status = await (hosts[o.uri.host]?.call() ?? 200);
            final response = Response<Object?>(
              requestOptions: o,
              statusCode: status,
              data: '[]',
            );
            if (status == 200) return h.resolve(response);
            h.reject(
              DioException.badResponse(
                statusCode: status,
                requestOptions: o,
                response: response,
              ),
            );
          },
        ),
      );
  });
  tearDown(() => dio.close(force: true));
  SearchPatience quick() => SearchPatience(
    withResults: const Duration(milliseconds: 300),
    withoutResults: const Duration(milliseconds: 300),
    unanswered: const Duration(milliseconds: 600),
  );

  test(
    'a site that never answers delays one search, then is skipped',
    () async {
      final gate = Completer<int>();
      hosts['bitsearch.example'] = () => gate.future;
      final up = _Source(TorrentSourceId.pirateBay, dio);
      final down = _Source(TorrentSourceId.bitsearch, dio);
      final repository = TorrentRepository([up, down], patience: quick);
      final result = await repository
          .search(query)
          .timeout(const Duration(seconds: 3));
      expect(result.releases.single.source, up.id);
      expect(result.failures.single.source, down.id);
      final second = await repository.only((_) => true).search(query);
      expect(second.failures.single.message, contains('Skipped'));
      expect(down.searches, 1);
      // Answering late ends the rest early.
      gate.complete(200);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await repository.search(query)).failures, isEmpty);
    },
  );

  test('a server error rests the source until the time is up', () async {
    var time = DateTime(2026);
    hosts['bitsearch.example'] = () => 522;
    final down = _Source(TorrentSourceId.bitsearch, dio);
    final repository = TorrentRepository([
      _Source(TorrentSourceId.pirateBay, dio),
      down,
    ], health: SourceHealth(now: () => time));
    expect(
      (await repository.search(query)).failures.single.message,
      'HTTP 522',
    );
    await repository.search(query);
    expect(down.searches, 1);
    time = time.add(SourceHealth.restFor);
    await repository.search(query);
    expect(down.searches, 2);
  });

  test('when every site hangs the search still ends and rests none', () async {
    hosts['bitsearch.example'] = () => Completer<int>().future;
    final down = _Source(TorrentSourceId.bitsearch, dio);
    final repository = TorrentRepository([down], patience: quick);
    final result = await repository
        .search(query)
        .timeout(const Duration(seconds: 3));
    expect(result.failures, hasLength(1));
    expect(repository.health.resting(down.id), isFalse);
  });

  test('a source busy with several quick requests is not cut off', () async {
    hosts['nyaa.example'] = () =>
        Future.delayed(const Duration(milliseconds: 150), () => 200);
    final repository = TorrentRepository([
      _Source(TorrentSourceId.pirateBay, dio),
      _Source(TorrentSourceId.nyaa, dio, requests: 6),
    ], patience: quick);
    final result = await repository.search(query);
    expect(result.failures, isEmpty);
    expect(result.releases, hasLength(2));
  });
}
