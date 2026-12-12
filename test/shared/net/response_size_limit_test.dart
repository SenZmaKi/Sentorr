import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:sentorr/shared/net/cache.dart';
import 'package:sentorr/shared/net/cache_tiers.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/net/response_size_limit.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late NetworkClient network;
  late String url;
  var chunked = false;
  setUp(() async {
    chunked = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      if (!chunked) r.response.contentLength = 1000;
      r.response.add(List.filled(1000, 0x61));
      await r.response.close();
    });
    url = 'http://127.0.0.1:${server.port}/';
    network = NetworkClient(http2: false);
  });
  tearDown(() async {
    await network.close();
    await server.close(force: true);
  });

  Matcher tooLarge() => throwsA(
    isA<DioException>().having(
      (e) => e.error,
      'error',
      isA<ResponseTooLarge>(),
    ),
  );

  for (final declared in [true, false]) {
    test('caps bodies ${declared ? 'with' : 'without'} a length', () async {
      chunked = !declared;
      await expectLater(
        network.dio.get<String>(
          url,
          options: Options(extra: {maxResponseBytesKey: 100}),
        ),
        tooLarge(),
      );
      final ok = await network.dio.get<String>(
        url,
        options: Options(extra: {maxResponseBytesKey: 1000}),
      );
      expect(ok.data, hasLength(1000));
    });
  }

  test('tells live, cached and offline answers apart', () async {
    final options = Options(extra: cachedRequest(CacheTier.catalogue));
    final live = await network.dio.get<String>(url, options: options);
    expect(isCachedResponse(live), isFalse);
    final hit = await network.dio.get<String>(url, options: options);
    expect(isCachedResponse(hit), isTrue);
    expect(isOfflineFallback(hit), isFalse);
    await server.close(force: true);
    final offline = await network.dio.get<String>(
      url,
      options: Options(
        extra: cachedRequest(CacheTier.catalogue, refresh: true),
      ),
    );
    expect(offline.extra[extraFromNetworkKey], isFalse);
    expect(isOfflineFallback(offline), isTrue);
  });
}
