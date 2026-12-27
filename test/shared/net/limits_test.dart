import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:sentorr/shared/net/cache_tiers.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/net/request_cancellation_scope.dart';
import 'package:sentorr/shared/net/response_size_limit.dart';
import 'package:sentorr/shared/net/http2_preferred_adapter.dart';
import 'package:test/test.dart';

void main() {
  test(
    'cancelled queued requests do not reach the server or leak permits',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final network = NetworkClient(http2: false, perHost: 1);
      final entered = Completer<void>();
      final release = Completer<void>();
      var requests = 0;
      server.listen((r) async {
        requests++;
        if (requests == 1) {
          entered.complete();
          await release.future;
        }
        r.response.write('ok');
        await r.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/';
      try {
        final first = network.dio.get(url);
        await entered.future;
        final token = CancelToken();
        final second = network.dio.get(url, cancelToken: token);
        final cancelled = expectLater(
          second,
          throwsA(
            isA<DioException>().having(
              (e) => e.type,
              'type',
              DioExceptionType.cancel,
            ),
          ),
        );
        final third = network.dio.get(url);
        token.cancel('superseded');
        await cancelled;
        release.complete();
        await first;
        await third;
        expect(requests, 2);
        await network.dio.get(url);
        expect(requests, 3);
      } finally {
        await network.close();
        await server.close(force: true);
      }
    },
  );

  test(
    'answers the cache gives to failed requests release their permits',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final network = NetworkClient(http2: false, perHost: 1);
      server.listen((r) async {
        r.response.write('cached');
        await r.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/';
      final options = Options(
        extra: cachedRequest(CacheTier.catalogue, refresh: true),
      );
      try {
        await network.dio.get<String>(
          url,
          options: Options(extra: cachedRequest(CacheTier.catalogue)),
        );
        await server.close(force: true);
        for (var i = 0; i < 3; i++) {
          final response = await network.dio
              .get<String>(url, options: options)
              .timeout(const Duration(seconds: 5));
          expect(response.data, 'cached');
        }
      } finally {
        await network.close();
        await server.close(force: true);
      }
    },
  );

  test('429 retry happens once, and mutations are not replayed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final network = NetworkClient(http2: false);
    var requests = 0;
    server.listen((r) async {
      requests++;
      r.response.statusCode = 429;
      r.response.headers.set('Retry-After', '0');
      await r.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}/';
    try {
      await expectLater(network.dio.get(url), throwsA(isA<DioException>()));
      expect(requests, 2);
      await expectLater(
        network.dio.post(url, data: {'mutation': 'write'}),
        throwsA(isA<DioException>()),
      );
      expect(requests, 3);
    } finally {
      await network.close();
      await server.close(force: true);
    }
  });

  test('rate-limit wait honours scoped cancellation', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final network = NetworkClient(http2: false);
    final seen = Completer<void>();
    var requests = 0;
    server.listen((r) async {
      requests++;
      r.response.statusCode = 429;
      r.response.headers.set('Retry-After', '20');
      await r.response.close();
      seen.complete();
    });
    final token = CancelToken();
    try {
      final future = runWithRequestCancelToken(
        token,
        () => network.dio.get('http://127.0.0.1:${server.port}/'),
      );
      final assertion = expectLater(
        future,
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      await seen.future;
      token.cancel();
      await assertion;
      expect(requests, 1);
    } finally {
      await network.close();
      await server.close(force: true);
    }
  });

  test('an unparseable Retry-After still settles the request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final network = NetworkClient(http2: false);
    var requests = 0;
    server.listen((r) async {
      requests++;
      r.response.statusCode = 429;
      r.response.headers.set('Retry-After', 'soon');
      await r.response.close();
    });
    try {
      await expectLater(
        network.dio
            .get('http://127.0.0.1:${server.port}/')
            .timeout(const Duration(seconds: 10)),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            429,
          ),
        ),
      );
      expect(requests, 2);
    } finally {
      await network.close();
      await server.close(force: true);
    }
  });

  test(
    'shared and short-lived clients use hybrid transport by default',
    () async {
      final network = NetworkClient();
      final dio = createDio();
      addTearDown(network.close);
      addTearDown(dio.close);
      for (final client in [network.dio, dio]) {
        final adapter = client.httpClientAdapter as ResponseSizeLimitAdapter;
        expect(adapter.inner, isA<Http2PreferredAdapter>());
      }
    },
  );

  test('binary responses use the native adapter directly', () async {
    final fallback = _RecordingAdapter();
    final adapter = Http2PreferredAdapter(fallbackAdapter: fallback);
    addTearDown(adapter.close);
    for (final type in [ResponseType.stream, ResponseType.bytes]) {
      final response = await adapter.fetch(
        RequestOptions(
          path: 'https://127.0.0.1:1/file',
          responseType: type,
          connectTimeout: const Duration(milliseconds: 100),
        ),
        null,
        null,
      );
      expect(response.statusCode, 200);
    }
    expect(fallback.types, [ResponseType.stream, ResponseType.bytes]);
  });

  test('HTTP2 preferred transport can request an HTTP1-only server', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final network = NetworkClient();
    final adapter = network.dio.httpClientAdapter as ResponseSizeLimitAdapter;
    expect(adapter.inner, isA<Http2PreferredAdapter>());
    server.listen((r) async {
      r.response.write('ok');
      await r.response.close();
    });
    try {
      expect(
        (await network.dio.get('http://127.0.0.1:${server.port}/')).data,
        'ok',
      );
    } finally {
      await network.close();
      await server.close(force: true);
    }
  });
}

class _RecordingAdapter implements HttpClientAdapter {
  final types = <ResponseType>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    types.add(options.responseType);
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}
