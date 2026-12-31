import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/library/torrent_changes.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/sync/served_files.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/metadata_fetcher.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_library.dart';

Future<void> _until(bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 25)) {
      throw TimeoutException('Timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

TorrentCandidate _candidate(TorrentRelease release) => TorrentCandidate(
  release: release,
  score: 1,
  qualityScore: 1,
  availabilityScore: 1,
  sizeScore: 1,
  requiresFileSelection: false,
);

void main() {
  late Directory root;
  late HttpServer server;
  late Session seedSession;
  late TorrentEngine engine;
  late NetworkClient network;
  late ProviderContainer container;
  late List<TorrentRelease> found;
  final torrents = <String, Uint8List>{};
  final item = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Film', releaseYear: 2019),
  );

  /// A torrent of its own video, whose tracker knows a seeder when [seeded].
  Future<TorrentRelease> release(
    String name, {
    required bool seeded,
    int resolution = 1080,
  }) async {
    final folder = await Directory('${root.path}/seed-$name').create();
    final file = await File('${folder.path}/Film.2019.1080p.$name.mkv')
        .writeAsBytes(
          List.generate(1024 * 1024 + 9, (i) => (i * 13 + name.length) % 251),
        );
    final data = torrents['/$name.torrent'] = createTorrentData(
      sourcePath: file.path,
      pieceSize: 64 * 1024,
    );
    final seed = seedSession.addTorrentData(
      torrentData: data,
      savePath: folder.path,
    );
    seed.unsetFlags(
      LibtorrentTorrentFlags.autoManaged | LibtorrentTorrentFlags.paused,
    );
    await _until(
      () => seed.getStatus().state == 5 && seedSession.listenPort != 0,
    );
    final base = 'http://127.0.0.1:${server.port}';
    final tracker = Uri.encodeComponent(
      // libtorrent only contacts local trackers under /announce.
      '$base/announce/${seeded ? 'seeded' : 'dead'}',
    );
    final magnet = Uri.parse('${seed.makeMagnetUri()}&tr=$tracker');
    return TorrentRelease(
      source: TorrentSourceId.pirateBay,
      name: 'Film 2019 1080p $name',
      infoHash: parseMagnetUri(magnet.toString()).infohashHex,
      magnet: magnet,
      torrentUrls: [Uri.parse('$base/$name.torrent')],
      seeders: 50,
      sizeBytes: 1024 * 1024 + 9,
      resolution: resolution,
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-replace-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final data = torrents[request.uri.path];
      if (data != null) {
        request.response.add(data);
      } else {
        final port = seedSession.listenPort;
        final peers = request.uri.path.endsWith('/seeded')
            ? [127, 0, 0, 1, port >> 8, port & 255]
            : <int>[];
        request.response.add([
          ...ascii.encode('d8:intervali60e5:peers${peers.length}:'),
          ...peers,
          101,
        ]);
      }
      await request.response.close();
    });
    seedSession = createSessionFromTags([
      LibtorrentTagItem.settingsString(
        LibtorrentSettingsTag.listenInterfaces,
        '127.0.0.1:0',
      ),
      for (final tag in [
        LibtorrentSettingsTag.enableDht,
        LibtorrentSettingsTag.enableLsd,
        LibtorrentSettingsTag.enableUpnp,
        LibtorrentSettingsTag.enableNatpmp,
        LibtorrentSettingsTag.enableOutgoingUtp,
        LibtorrentSettingsTag.enableIncomingUtp,
      ])
        LibtorrentTagItem.settingsBool(tag, false),
    ]);
    engine = TorrentEngine(
      settings: const TorrentEngineSettings(
        transport: TorrentTransport.tcpOnly,
        enableDht: false,
        enableLsd: false,
        enableUpnp: false,
        enableNatPmp: false,
        listenInterfaces: '127.0.0.1:0',
      ),
    );
    network = NetworkClient(http2: false, logging: false);
    container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(
          await AppPaths.initialize(rootDirectory: root),
        ),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        torrentEngineProvider.overrideWithValue(engine),
        networkClientProvider.overrideWithValue(network),
        torrentMetadataProvider.overrideWith(
          (ref) => TorrentMetadataFetcher(
            ref.watch(networkClientProvider).dio,
            allowPrivateNetworks: true,
          ),
        ),
        torrentSearchProvider.overrideWithValue(
          (item, {title, cancel}) async => TorrentResolution(
            query: TorrentQuery(title: 'Film'),
            candidates: found.map(_candidate).toList(),
            failures: const [],
          ),
        ),
        ...libraryOverrides(),
      ],
    );
    await container
        .read(downloadQueueProvider)
        .initialize(const DownloadSettings(seedingMode: SeedingMode.disabled));
    container.listen(downloadsProvider, (_, _) {});
  });
  tearDown(() async {
    await container.read(downloadQueueProvider).dispose();
    container.dispose();
    await engine.close();
    seedSession.close();
    await network.close();
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test(
    'a dead download moves to a torrent that sends data, passing dead ones',
    () async {
      final dead = await release('dead', seeded: false);
      final alsoDead = await release('alsodead', seeded: false);
      final alive = await release('alive', seeded: true);
      found = [dead, alsoDead, alive];
      final planner = container.read(downloadPlannerProvider);
      await planner.download(item, torrent: _candidate(dead));
      final before = container.read(libraryProvider).single;
      final tried = <String>{};
      expect(
        await planner.replaceStalled(
          before,
          tried: tried,
          stalled: () => true,
          probe: const Duration(seconds: 8),
        ),
        isTrue,
      );
      expect(tried, {dead.infoHash, alsoDead.infoHash, alive.infoHash});
      final after = container.read(libraryProvider).single;
      expect(after.release.infoHash, alive.infoHash);
      expect(after.path, before.path);
      await _until(
        () => container.read(offlineStateProvider(item.id)) is Downloaded,
      );
      expect(
        await File(after.path).readAsBytes(),
        await File(p.join(root.path, 'seed-alive', 'Film.2019.1080p.alive.mkv'))
            .readAsBytes(),
      );
      await _until(() => engine.torrents.isEmpty);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('with nothing better the download stays exactly as it was', () async {
    final dead = await release('dead', seeded: false);
    final alsoDead = await release('alsodead', seeded: false);
    found = [dead, alsoDead];
    final planner = container.read(downloadPlannerProvider);
    await planner.download(item, torrent: _candidate(dead));
    final before = container.read(libraryProvider).single;
    expect(
      await planner.replaceStalled(
        before,
        tried: {},
        stalled: () => true,
        probe: const Duration(seconds: 2),
      ),
      isFalse,
    );
    expect(before.sameFile(container.read(libraryProvider).single), isTrue);
    expect(
      container.read(downloadQueueProvider).items.single.status.isTerminal,
      isFalse,
    );
    await _until(() => engine.torrents.length == 1);
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('a download in use is neither replaced nor deleted later', () async {
    final dead = await release('dead', seeded: false);
    final alive = await release('alive', seeded: true);
    found = [dead, alive];
    final planner = container.read(downloadPlannerProvider);
    await planner.download(item, torrent: _candidate(dead));
    final before = container.read(libraryProvider).single;
    await ServedFiles.shared.during(before.path, () async {
      expect(
        await planner.replaceStalled(
          before,
          tried: {},
          stalled: () => true,
          probe: const Duration(seconds: 8),
        ),
        isFalse,
      );
    });
    expect(container.read(pendingRemovalsProvider), isEmpty);
    await container.read(libraryProvider.notifier).removeDeferred();
    expect(before.sameFile(container.read(libraryProvider).single), isTrue);
  }, timeout: const Timeout(Duration(seconds: 90)));

  group("the viewer's pick", () {
    late TorrentRelease dead, alive;
    late DownloadPlanner planner;
    late LibraryEntry before;
    // After one failed connection libtorrent waits 10 s before the next.
    const probe = Duration(seconds: 30);

    setUp(() async {
      dead = await release('dead', seeded: false);
      alive = await release('alive', seeded: true, resolution: 2160);
      found = [];
      planner = container.read(downloadPlannerProvider);
      await planner.download(item, torrent: _candidate(dead));
      before = container.read(libraryProvider).single;
    });

    void untouched() {
      expect(before.sameFile(container.read(libraryProvider).single), isTrue);
      expect(container.read(pendingRemovalsProvider), isEmpty);
      expect(container.read(planningProvider), isEmpty);
    }

    test('of another quality takes over, paused if it was, in place', () async {
      final queue = container.read(downloadQueueProvider);
      final other = PlaybackItem(
        title: ImdbTitle(id: 'tt2', title: 'Other'),
      );
      await planner.download(
        other,
        torrent: _candidate(await release('other', seeded: false)),
      );
      await queue.pause(before.downloadId);
      var committed = false;
      await planner.changeTorrent(
        before,
        _candidate(alive),
        cancel: CancelToken(),
        onCommit: () => committed = true,
        probe: probe,
      );
      expect(committed, isTrue);
      final after = container.read(libraryProvider.notifier).entry(item.id)!;
      expect(after.release.infoHash, alive.infoHash);
      expect(after.origin, before.origin);
      expect(queue.items.first.id, after.downloadId);
      expect(queue.items.first.status, DownloadStatus.paused);
      await queue.resume(after.downloadId);
      await _until(
        () => container.read(offlineStateProvider(item.id)) is Downloaded,
      );
    });

    test('that sends nothing leaves the download as it was', () async {
      final silent = await release('silent', seeded: false);
      await expectLater(
        planner.changeTorrent(
          before,
          _candidate(silent),
          cancel: CancelToken(),
          probe: const Duration(seconds: 2),
        ),
        throwsA(isA<DownloadPlanException>()),
      );
      untouched();
      await _until(() => engine.torrents.length == 1);
    });

    test('is refused while the file is streamed, deleting nothing', () async {
      final cancel = CancelToken();
      Future<void> change() => planner.changeTorrent(
        before,
        _candidate(alive),
        cancel: cancel,
        probe: probe,
      );
      final streamed = throwsA(
        isA<DownloadPlanException>().having(
          (e) => e.message,
          'message',
          contains('streaming it'),
        ),
      );
      await ServedFiles.shared.during(before.path, () async {
        await expectLater(change(), streamed);
      });
      // Streamed only once the new torrent is being tried.
      final trying = change();
      await ServedFiles.shared.during(
        before.path,
        () => expectLater(trying, streamed),
      );
      untouched();
      await container.read(libraryProvider.notifier).removeDeferred();
      untouched();
    });

    test('cancelled while it is tried changes nothing', () async {
      final silent = await release('silent', seeded: false);
      final cancel = CancelToken();
      final change = planner.changeTorrent(
        before,
        _candidate(silent),
        cancel: cancel,
        probe: probe,
      );
      final stopped = expectLater(change, throwsA(isA<DioException>()));
      await _until(() => engine.torrents.length == 2);
      cancel.cancel();
      await stopped;
      untouched();
      await _until(() => engine.torrents.length == 1);
    });

    test('is dropped when the download is removed meanwhile', () async {
      final changes = container.read(torrentChangesProvider.notifier);
      final silent = await release('silent', seeded: false);
      final change = changes.change(before, _candidate(silent));
      await expectLater(
        changes.change(before, _candidate(alive)),
        throwsA(isA<DownloadPlanException>()),
      );
      await _until(() => engine.torrents.length == 2);
      await container.read(libraryProvider.notifier).remove(item.id);
      await change;
      expect(container.read(libraryProvider), isEmpty);
      expect(container.read(torrentChangesProvider), isEmpty);
      await _until(() => engine.torrents.isEmpty);
    });
  }, timeout: const Timeout(Duration(seconds: 90)));
}
