import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/budget.dart';
import 'package:sentorr/library/layout.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/sync/client.dart';
import 'package:sentorr/sync/copies.dart';
import 'package:sentorr/sync/copy_offer.dart';
import 'package:sentorr/sync/identity.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/peers.dart';
import 'package:sentorr/sync/service.dart';

import '../support/fake_library.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';

/// Sends every peer request to a plain local server.
class LocalClient extends PeerClient {
  LocalClient(this.at)
    : super(DeviceIdentity.generate('Client'), port: () => 1);
  final Uri at;
  final transport = HttpClient();
  final gets = <String>[];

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
    if (method == 'GET') gets.add(headers[HttpHeaders.rangeHeader] ?? '');
    final request = await transport.openUrl(method, at);
    headers.forEach(request.headers.set);
    final response = await request.close();
    return response;
  }

  @override
  void close() {
    transport.close(force: true);
    super.close();
  }
}

/// Waits on the viewer for room until the wait is withdrawn.
class AskingBudget extends DownloadBudget {
  AskingBudget(super.ref);
  final asked = <String>[];
  bool blocking = false;
  @override
  Future<void> fit(LibraryEntry entry, {CancelToken? cancel}) async {
    asked.add(entry.id);
    if (!blocking || asked.length > 1) return;
    await (cancel?.whenCancel ?? Completer<void>().future);
    throw const DownloadBudgetFull();
  }
}

class Service extends SyncService {
  Service(super.ref, this.transport);
  final LocalClient transport;
  @override
  PeerClient get client => transport;
}

final _item = PlaybackItem(
  title: ImdbTitle(id: 'tt7', title: 'Movie'),
);

void main() {
  late Directory root;
  late HttpServer server;
  late LocalClient client;
  late ProviderContainer c;
  late DeviceIdentity source;

  /// What the source sends for a GET; HEAD always answers with the ETag.
  late Future<void> Function(HttpRequest) serveGet;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-copy-robust-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.headers.set(HttpHeaders.etagHeader, '"v"');
      if (request.method == 'GET') return serveGet(request);
      request.response.contentLength = 4;
      await request.response.close();
    });
    client = LocalClient(Uri.http('127.0.0.1:${server.port}', '/media'));
    source = DeviceIdentity.generate('Source');
    final paired = PairedDevice(
      id: source.id,
      name: source.name,
      certificatePem: source.certificatePem,
      pairedAt: DateTime.now(),
      address: (host: '127.0.0.1', port: server.port),
    );
    c = ProviderContainer(
      overrides: [
        internetProbeProvider.overrideWithValue(() async => false),
        ...syncOverrides(devices: [paired]),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...libraryOverrides(),
        downloadsDirectoryProvider.overrideWithValue(root.path),
        peersProvider.overrideWith(() => FixedPeers({})),
        syncServiceProvider.overrideWith((ref) => Service(ref, client)),
        downloadBudgetProvider.overrideWith(AskingBudget.new),
      ],
    );
  });

  tearDown(() async {
    c.dispose();
    client.close();
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  CopyOffer offer([PlaybackItem? item]) => CopyOffer([
    (
      deviceId: source.id,
      deviceName: source.name,
      media: PeerMedia(
        item: item ?? _item,
        size: 4,
        name: 'Movie.mkv',
        release: fakeRelease(3),
        fileIndex: 0,
        version: 'v',
      ),
    ),
  ]);

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 400 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  Future<void> sendAll(HttpRequest request) async {
    request.response.contentLength = 4;
    request.response.add([9, 9, 9, 9]);
    await request.response.close();
  }

  test('a source that stalls fails the copy and keeps its part', () async {
    final stalled = <Socket>[];
    addTearDown(() {
      for (final socket in stalled) {
        socket.destroy();
      }
    });
    serveGet = (request) async {
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write('HTTP/1.1 200 OK\r\ncontent-length: 4\r\netag: "v"\r\n\r\n');
      socket.add([1, 2]);
      await socket.flush();
      stalled.add(socket);
    };
    final copies = c.read(peerCopiesProvider)
      ..stallTimeout = const Duration(milliseconds: 300);
    copies.start(offer());
    await until(() => c.read(copyingProvider).isEmpty);
    expect(c.read(copyingProvider), isEmpty);
    expect(c.read(libraryProvider), isEmpty);
    final layout = layoutFor(_item, root.path, 'Movie.mkv');
    final part = File('${p.join(layout.directory, layout.name)}.part');
    expect(await part.readAsBytes(), [1, 2]);

    // The queue is free: a retry resumes where the stalled copy stopped.
    serveGet = (request) async {
      request.response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes 2-3/4')
        ..contentLength = 2
        ..add([3, 4]);
      await request.response.close();
    };
    copies.start(offer());
    await until(() => c.read(libraryProvider).isNotEmpty);
    final entry = c.read(libraryProvider).single;
    expect(await File(entry.path).readAsBytes(), [1, 2, 3, 4]);
    expect(client.gets, ['', 'bytes=2-']);
  });

  test('starting a copy already under way does not fetch it twice', () async {
    final gate = Completer<void>();
    serveGet = (request) async {
      await gate.future;
      await sendAll(request);
    };
    final copies = c.read(peerCopiesProvider);
    copies.start(offer());
    copies.start(offer());
    await until(() => client.gets.isNotEmpty);
    gate.complete();
    await until(() => c.read(libraryProvider).isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(client.gets, hasLength(1));
    expect(await File(c.read(libraryProvider).single.path).readAsBytes(), [
      9,
      9,
      9,
      9,
    ]);
  });

  test('a copy replaces a file already in its place', () async {
    serveGet = sendAll;
    final layout = layoutFor(_item, root.path, 'Movie.mkv');
    final target = File(p.join(layout.directory, layout.name));
    await target.create(recursive: true);
    await target.writeAsBytes([0]);
    c.read(peerCopiesProvider).start(offer());
    await until(() => c.read(libraryProvider).isNotEmpty);
    expect(await target.readAsBytes(), [9, 9, 9, 9]);
    expect(await File('${target.path}.part').exists(), isFalse);
  });

  test('cancelling a copy waiting for budget room frees the queue', () async {
    serveGet = sendAll;
    final budget = c.read(downloadBudgetProvider) as AskingBudget
      ..blocking = true;
    final copies = c.read(peerCopiesProvider);
    final other = PlaybackItem(
      title: ImdbTitle(id: 'tt9', title: 'Other'),
    );
    copies.start(offer());
    copies.start(offer(other));
    await until(() => budget.asked.isNotEmpty);
    await copies.cancel(_item.id);
    await until(() => c.read(libraryProvider).isNotEmpty);
    expect(c.read(libraryProvider).single.item.id, other.id);
  });

  test('a source sending more than the file holds is refused', () async {
    serveGet = (request) async {
      request.response.add(List.filled(64, 9));
      await request.response.close();
    };
    c.read(peerCopiesProvider).start(offer());
    await until(() => c.read(copyingProvider).isEmpty);
    expect(c.read(libraryProvider), isEmpty);
    final layout = layoutFor(_item, root.path, 'Movie.mkv');
    final part = File('${p.join(layout.directory, layout.name)}.part');
    expect(await part.length(), lessThanOrEqualTo(4));
  });

  test('a refusal whose body stalls does not hold the queue', () async {
    final stalled = <Socket>[];
    addTearDown(() {
      for (final socket in stalled) {
        socket.destroy();
      }
    });
    serveGet = (request) async {
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write('HTTP/1.1 404 Not Found\r\ncontent-length: 100\r\n\r\nx');
      await socket.flush();
      stalled.add(socket);
    };
    c.read(peerCopiesProvider).start(offer());
    await until(() => c.read(copyingProvider).isEmpty);
    expect(c.read(copyingProvider), isEmpty);
  });

  test('an offer accepted after the item arrived here is not copied', () async {
    serveGet = sendAll;
    final file = await File(p.join(root.path, 'local.mkv')).writeAsBytes([5]);
    await c
        .read(libraryProvider.notifier)
        .add(
          LibraryEntry(
            item: _item,
            downloadId: 'local',
            release: fakeRelease(8),
            fileIndex: 0,
            path: file.path,
            addedAt: DateTime(2026),
          ),
        );
    c.read(peerCopiesProvider).start(offer());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(client.gets, isEmpty);
    expect(c.read(libraryProvider).single.downloadId, 'local');
  });
}
