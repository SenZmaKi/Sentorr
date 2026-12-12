import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/file_response.dart';
import 'package:sentorr/sync/served_files.dart';

void main() {
  test('a file counts as served until every reader finishes', () async {
    final served = ServedFiles();
    final first = Completer<void>(), second = Completer<void>();
    final a = served.during('/media/a.mkv', () => first.future);
    final b = served.during('/media/./a.mkv', () => second.future);
    expect(served.serving('/media/a.mkv'), isTrue);
    first.complete();
    await a;
    expect(served.serving('/media/a.mkv'), isTrue);
    second.complete();
    await b;
    expect(served.serving('/media/a.mkv'), isFalse);
    // A failed send stops counting too.
    await expectLater(
      served.during('/media/a.mkv', () async => throw StateError('x')),
      throwsStateError,
    );
    expect(served.serving('/media/a.mkv'), isFalse);
  });

  test('sending a file marks it served while the body goes out', () async {
    final dir = await Directory.systemTemp.createTemp('sentorr-served-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/a.mkv')
      ..writeAsBytesSync(List.filled(64, 1));
    final served = ServedFiles();
    final seen = <bool>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await sendFile(
        request,
        file,
        version: (stat) {
          seen.add(served.serving(file.path));
          return 'v';
        },
        served: served,
      );
    });
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.get('127.0.0.1', server.port, '/');
    final response = await request.close();
    final bytes = await response.fold<int>(0, (n, c) => n + c.length);
    expect(bytes, 64);
    expect(seen, [true]);
    expect(served.serving(file.path), isFalse);
  });
}
