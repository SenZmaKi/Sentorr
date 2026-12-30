import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/metadata_fetcher.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_queue.dart';
import '../support/fake_torrents.dart';

/// Hands out [metadata], or fails without it.
class _Metadata extends TorrentMetadataFetcher {
  _Metadata() : super(Dio());
  Uint8List? metadata;

  @override
  Future<Uint8List> fetch(TorrentRelease release, CancelToken cancel) async =>
      metadata ?? (throw const DownloadPlanException('No metadata.'));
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
  late FakeQueue queue;
  late LibraryEntry failed;
  late ProviderContainer container;
  late _Metadata metadata;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-retry-');
    final partial = File('${root.path}/old/Old.mkv')
      ..createSync(recursive: true)
      ..writeAsStringSync('gigabytes of it');
    failed = LibraryEntry(
      item: PlaybackItem(title: fakeTitle(1)),
      downloadId: 'd1',
      release: fakeRelease(1),
      fileIndex: 0,
      path: partial.path,
      addedAt: DateTime(2026),
    );
    queue = FakeQueue(root, [
      DownloadItem(
        id: 'd1',
        job: TorrentDownloadJob(
          title: 'd1',
          magnet: fakeRelease(1).magnet,
          destinationDirectory: partial.parent.path,
        ),
        status: DownloadStatus.failed,
        files: const [DownloadFileProgress(0, 'Old.mkv', 100, 90)],
      ),
    ]);
    metadata = _Metadata();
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
    final network = NetworkClient(http2: false, logging: false);
    container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(
          await AppPaths.initialize(rootDirectory: root),
        ),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        networkClientProvider.overrideWithValue(network),
        torrentEngineProvider.overrideWithValue(engine),
        torrentMetadataProvider.overrideWithValue(metadata),
        torrentSearchProvider.overrideWithValue(
          (item, {title, cancel}) async => TorrentResolution(
            query: TorrentQuery(title: 'Title 1'),
            candidates: const [],
            failures: const [],
          ),
        ),
        downloadQueueProvider.overrideWithValue(queue),
        downloadsProvider.overrideWith((ref) => Stream.value(queue.items)),
        downloadsDirectoryProvider.overrideWithValue('${root.path}/new'),
        ...libraryOverrides([failed]),
        ...watchHistoryOverrides(),
        ...followedSeriesOverrides(),
        ...watchingOverrides(const []),
      ],
    );
    container.listen(downloadsProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    addTearDown(() async {
      container.dispose();
      await engine.close();
      network.close();
      await root.delete(recursive: true);
    });
  });

  test('picking the torrent that failed goes on with its data', () async {
    await container
        .read(downloadPlannerProvider)
        .download(failed.item, torrent: _candidate(failed.release));
    expect(queue.resumed, ['d1']);
    expect(queue.enqueued, isEmpty);
    expect(File(failed.path).existsSync(), isTrue);
  });

  test('a replacement that never gets ready costs nothing', () async {
    await expectLater(
      container
          .read(downloadPlannerProvider)
          .download(failed.item, torrent: _candidate(fakeRelease(2))),
      throwsA(isA<DownloadPlanException>()),
    );
    expect(File(failed.path).existsSync(), isTrue);
    expect(container.read(libraryProvider).single.downloadId, 'd1');
    expect(queue.cancelled, isEmpty);
  });

  test('a replacement that is ready takes the failed one\'s place', () async {
    final video = File('${root.path}/seed/Title.1.2026.1080p.mkv')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(100000, 7));
    metadata.metadata = createTorrentData(
      sourcePath: video.path,
      pieceSize: 16 * 1024,
    );
    // `info` is the last key, unless v2 piece layers follow it.
    final bytes = metadata.metadata!;
    final text = latin1.decode(bytes);
    final layers = text.indexOf('12:piece layers');
    final info = bytes.sublist(
      text.indexOf('4:info') + 6,
      layers < 0 ? bytes.length - 1 : layers,
    );
    final hash = sha1.convert(info).toString();
    final release = TorrentRelease(
      source: TorrentSourceId.pirateBay,
      name: 'Title 1 2026 1080p',
      infoHash: hash,
      magnet: Uri.parse('magnet:?xt=urn:btih:$hash'),
      seeders: 1,
      sizeBytes: 100000,
      resolution: 1080,
    );
    await container
        .read(downloadPlannerProvider)
        .download(failed.item, torrent: _candidate(release));
    expect(queue.enqueued, hasLength(1));
    expect(queue.cancelled, ['d1']);
    expect(File(failed.path).existsSync(), isFalse);
    expect(container.read(libraryProvider).single.downloadId, 'new-1');
  });
}
