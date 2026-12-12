import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/client.dart';
import 'package:sentorr/sync/file_response.dart';
import 'package:sentorr/sync/identity.dart';
import 'package:sentorr/sync/media_proxy.dart';
import 'package:sentorr/sync/models.dart';

/// Sends every peer request to a plain local server.
class _Client extends PeerClient {
  _Client(this.at) : super(DeviceIdentity.generate('Viewer'), port: () => 1);
  final Uri at;
  final transport = HttpClient();

  @override
  Future<HttpClientResponse> open(
    DeviceAddress to,
    String fp,
    String path, {
    Map<String, dynamic>? body,
    String method = 'GET',
    Map<String, String> headers = const {},
    PeerRequest? cancellation,
  }) async {
    final request = await transport.openUrl(method, at);
    headers.forEach(request.headers.set);
    return request.close();
  }

  @override
  void close() {
    transport.close(force: true);
    super.close();
  }
}

void main() {
  late HttpServer source;
  late _Client client;
  late MediaProxy proxy;
  late Future<void> Function(HttpRequest) serve;
  final player = HttpClient();

  setUp(() async {
    source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    source.listen((request) => serve(request));
    client = _Client(Uri.http('127.0.0.1:${source.port}', '/'));
    proxy = MediaProxy(
      client,
      (_) => (address: (host: '127.0.0.1', port: 1), fingerprint: 'f'),
    );
    await proxy.start();
  });

  tearDown(() async {
    await proxy.close();
    client.close();
    await source.close(force: true);
  });
  tearDownAll(() => player.close(force: true));

  Future<HttpClientResponse> play({String? range}) async {
    final request = await player.getUrl(proxy.url('laptop', 'tt1')!);
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    return request.close();
  }

  test(
    'a read the source refuses to resume ends the player response',
    () async {
      serve = (request) async {
        if (request.headers.value(HttpHeaders.rangeHeader) != null) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.write('HTTP/1.1 200 OK\r\ncontent-length: 10\r\n\r\n');
        socket.add([1, 2, 3, 4]);
        await socket.flush();
        socket.destroy();
      };
      final response = await play();
      expect(response.statusCode, HttpStatus.ok);
      final received = <int>[];
      await response
          .listen(received.addAll)
          .asFuture<void>()
          .catchError((Object _) {})
          .timeout(const Duration(seconds: 5));
      expect(received.length, lessThan(10));
    },
  );

  test('an unsatisfiable range keeps its length for the player', () async {
    serve = (request) async {
      request.response
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */10')
        ..contentLength = 0;
      await request.response.close();
    };
    final response = await play(range: 'bytes=20-');
    expect(response.statusCode, HttpStatus.requestedRangeNotSatisfiable);
    expect(
      response.headers.value(HttpHeaders.contentRangeHeader),
      'bytes */10',
    );
    await response.drain<void>();
  });

  test('a range too large to read is ignored, not taken as a suffix', () {
    expect(parseRange('bytes=99999999999999999999999-5', 10), isNull);
    expect(parseRange('bytes=0-99999999999999999999999', 10), isNull);
    expect(parseRange('bytes=-5', 10), (start: 5, end: 9));
    expect(parseRange('bytes=2-', 10), (start: 2, end: 9));
  });
}
