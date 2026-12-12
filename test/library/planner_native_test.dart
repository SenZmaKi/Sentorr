import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/reusable_torrent.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/metadata_fetcher.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_library.dart';

Future<void> waitUntil(bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 25)) {
      throw TimeoutException('Timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final mode in ['search', 'playing', 'cached']) {
    _plannerTest(mode);
  }
}

void _plannerTest(String mode) {
  test(
    '$mode saves an episode into the library layout and plays from disk',
    () async {
      final root = await Directory.systemTemp.createTemp('sentorr-planner-');
      final seedDir = await Directory('${root.path}/seed').create();
      final bytes = Uint8List.fromList(
        List.generate(1024 * 1024 + 9, (i) => (i * 13 + 5) % 251),
      );
      final source = await File('${seedDir.path}/Show.S01E03.1080p.mkv')
          .writeAsBytes(bytes);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final base = 'http://127.0.0.1:${server.port}';
      var seedPort = 0, metadataRequests = 0, searches = 0;
      late Uint8List metadata;
      server.listen((request) async {
        if (request.uri.path == '/movie.torrent') {
          metadataRequests++;
          request.response.add(metadata);
        } else {
          final peers = seedPort == 0
              ? <int>[]
              : [127, 0, 0, 1, seedPort >> 8, seedPort & 255];
          request.response.add([
            ...ascii.encode('d8:intervali60e5:peers${peers.length}:'),
            ...peers,
            101,
          ]);
        }
        await request.response.close();
      });
      metadata = createTorrentData(
        sourcePath: source.path,
        pieceSize: 64 * 1024,
      );
      final seedSession = createSessionFromTags([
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
      final seed = seedSession.addTorrentData(
        torrentData: metadata,
        savePath: seedDir.path,
      );
      seed.unsetFlags(
        LibtorrentTorrentFlags.autoManaged | LibtorrentTorrentFlags.paused,
      );
      await waitUntil(
        () => seed.getStatus().state == 5 && seedSession.listenPort != 0,
      );
      seedPort = seedSession.listenPort;
      final magnet = Uri.parse(
        '${seed.makeMagnetUri()}&tr=${Uri.encodeComponent('$base/announce')}',
      );
      final release = TorrentRelease(
        source: TorrentSourceId.pirateBay,
        name: 'Show S01E03 1080p',
        infoHash: parseMagnetUri(magnet.toString()).infohashHex,
        magnet: magnet,
        torrentUrls: [Uri.parse('$base/movie.torrent')],
        seeders: 1,
        sizeBytes: bytes.length,
        resolution: 1080,
      );
      final engine = TorrentEngine(
        settings: const TorrentEngineSettings(
          transport: TorrentTransport.tcpOnly,
          enableDht: false,
          enableLsd: false,
          enableUpnp: false,
          enableNatPmp: false,
          listenInterfaces: '127.0.0.1:0',
        ),
      );
      final library = MemoryLibrary();
      final network = NetworkClient(http2: false, logging: false);
      final container = ProviderContainer(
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
          torrentSearchProvider.overrideWithValue((
            item, {
            title,
            cancel,
          }) async {
            searches++;
            return TorrentResolution(
              query: TorrentQuery(title: 'Show'),
              candidates: [
                TorrentCandidate(
                  release: release,
                  score: 1,
                  qualityScore: 1,
                  availabilityScore: 1,
                  sizeScore: 1,
                  requiresFileSelection: false,
                ),
              ],
              failures: const [],
            );
          }),
          ...libraryOverrides(const [], library),
        ],
      );
      final item = PlaybackItem(
        title: ImdbTitle(id: 'tt90', title: 'The Pilot'),
        series: ImdbTitle(id: 'tt9', title: 'Show', releaseYear: 2019),
        season: 1,
        episode: 3,
      );
      final offline = Provider((ref) => offlineSourceFor(ref, item));
      final expected = p.join(
        root.path,
        'downloads',
        'Show (2019)',
        'Season 01',
        'Show S01E03.mkv',
      );
      TorrentStreamSession? session;
      try {
        await container
            .read(downloadQueueProvider)
            .initialize(
              const DownloadSettings(seedingMode: SeedingMode.indefinitely),
            );
        container.listen(downloadsProvider, (_, _) {});
        final planner = container.read(downloadPlannerProvider);
        TorrentStream? playing;
        final handoff = Stopwatch();
        if (mode == 'search') {
          handoff.start();
          await planner.download(item);
        } else {
          final cache = Directory(p.join(root.path, 'cache', release.infoHash));
          await cache.create(recursive: true);
          await source.copy(p.join(cache.path, p.basename(source.path)));
          final opened = session = TorrentStreamSession(
            engine: engine,
            config: TorrentStreamConfig(
              cacheDirectory: cache.parent.path,
              retainedDirectory: release.infoHash,
            ),
          );
          final files = await opened.open(TorrentSource.metadata(metadata));
          final stream = await opened.prepareFile(
            files.single.index,
            prepareContainer: false,
            indexMedia: false,
          );
          if (mode == 'cached') {
            await opened.close();
          } else {
            playing = stream;
          }
          seed.pause();
          handoff.start();
          await planner.downloadStream(
            item,
            ReusableTorrent.fromFile(release, stream.file),
            metadata: metadata,
            directory: cache.path,
            storage: mode == 'cached'
                ? TorrentStorage.cached
                : TorrentStorage.temporary,
          );
          expect(
            File(p.join(cache.path, stream.file.path)).existsSync(),
            false,
          );
        }
        expect(handoff.elapsed, lessThan(const Duration(seconds: 8)));
        await container
            .read(downloadQueueProvider)
            .configure(
              const DownloadSettings(seedingMode: SeedingMode.disabled),
            );
        final entry = container.read(libraryProvider).single;
        expect(searches, mode == 'search' ? 1 : 0);
        expect(metadataRequests, mode == 'search' ? 1 : 0);
        expect(
          container.read(downloadQueueProvider).items.single.job.magnet,
          isNull,
        );
        expect(entry.path, expected);
        expect(library.saved.single.id, 'tt90');
        await waitUntil(
          () => container.read(offlineStateProvider('tt90')) is Downloaded,
        );
        expect(await File(expected).readAsBytes(), bytes);
        expect(container.read(offline), isA<LocalFile>());
        if (playing != null) {
          final client = HttpClient();
          try {
            final request = await client.getUrl(playing.uri);
            request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-63');
            final response = await request.close();
            expect(response.statusCode, HttpStatus.partialContent);
            expect(
              await response.expand((chunk) => chunk).toList(),
              bytes.take(64),
            );
          } finally {
            client.close(force: true);
          }
          await session!.close();
        }
        // The planner's hold is gone; the finished download let go too.
        await waitUntil(() => engine.torrents.isEmpty);

        final resume = File(
          p.join(p.dirname(p.dirname(expected)), '.${entry.infoHash}.resume'),
        );
        expect(await resume.exists(), true);
        final sibling = File(p.join(p.dirname(expected), 'Show S01E04.mkv'));
        await sibling.writeAsBytes(bytes);
        await container
            .read(libraryProvider.notifier)
            .add(
              LibraryEntry(
                item: PlaybackItem(
                  title: ImdbTitle(id: 'tt91', title: 'Next episode'),
                  series: item.series,
                  season: 1,
                  episode: 4,
                ),
                downloadId: 'other-download',
                release: entry.release,
                fileIndex: 1,
                path: sibling.path,
                addedAt: DateTime.now(),
              ),
            );
        await container.read(libraryProvider.notifier).remove('tt90');
        expect(File(expected).existsSync(), false);
        expect(await resume.exists(), true);
        expect(await sibling.exists(), true);
        await container.read(libraryProvider.notifier).remove('tt91');
        expect(await resume.exists(), false);
        expect(Directory(p.dirname(p.dirname(expected))).existsSync(), false);
        expect(
          container.read(offlineStateProvider('tt90')),
          isA<NotDownloaded>(),
        );
      } finally {
        await session?.close();
        // Provider disposal cannot await the queue's final persistence write.
        await container.read(downloadQueueProvider).dispose();
        container.dispose();
        await engine.close();
        seedSession.close();
        await network.close();
        await server.close(force: true);
        await root.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
