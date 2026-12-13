import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/library/integrity.dart';
import 'package:sentorr/library/local_metadata.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/verification_session.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/settle_downloads.dart' show settleUntil;
import '../support/fake_download_torrents.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

/// Holds metadata until the test releases it.
class GatedIntegrity extends LibraryIntegrity {
  GatedIntegrity(super.ref);
  final gate = Completer<void>();

  @override
  Future<Uint8List?> metadata(LibraryEntry entry) async {
    await gate.future;
    return Uint8List(1);
  }
}

void main() {
  late Directory root;
  late DownloadQueue queue;
  ProviderContainer? container;
  final torrents = FakeTorrents();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-guard-');
    queue = DownloadQueue(
      torrents,
      DownloadRepository(JsonFileStore(File('${root.path}/queue.json'))),
    );
    await queue.initialize(
      const DownloadSettings(seedingMode: SeedingMode.disabled),
    );
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await queue.dispose();
    await root.delete(recursive: true);
  });

  Future<LibraryEntry> entry(int n) async {
    final file = File('${root.path}/$n/movie.mkv');
    await file.create(recursive: true);
    return LibraryEntry(
      item: PlaybackItem(title: fakeTitle(n)),
      downloadId: 'cleared-$n',
      release: fakeRelease(n),
      fileIndex: 0,
      path: file.path,
      addedAt: DateTime(2026),
    );
  }

  ProviderContainer start(List<LibraryEntry> library, {bool gated = false}) =>
      container = ProviderContainer(
        overrides: [
          ...libraryOverrides(library),
          internetProbeProvider.overrideWithValue(() async => false),
          downloadQueueProvider.overrideWithValue(queue),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          if (gated) libraryIntegrityProvider.overrideWith(GatedIntegrity.new),
        ],
      );

  test('verification sessions keep discovery off and honour the proxy', () {
    const network = NetworkSettings(
      proxy: ProxySettings(
        kind: TorrentProxyKind.socks5,
        host: 'proxy.local',
        port: 1080,
      ),
      networkInterface: 'wg0',
    );
    final settings = verificationSettingsOf(network);
    expect(settings.enableDht, isFalse);
    expect(settings.enableLsd, isFalse);
    expect(settings.enableUpnp, isFalse);
    expect(settings.enableNatPmp, isFalse);
    expect(settings.listenInterfaces, '127.0.0.1:0');
    expect(settings.defaultTrackers, isEmpty);
    expect(settings.proxy.kind, TorrentProxyKind.socks5);
    expect(settings.proxy.host, 'proxy.local');
    expect(settings.networkInterface, 'wg0');
    expect(settings.validate, returnsNormally);
  });

  test(
    'a torrent still downloading is not verified by a second session',
    () async {
      final movie = await entry(1);
      await queue.enqueue(
        TorrentDownloadJob(
          title: 'pack',
          magnet: Uri.parse(
            'magnet:?xt=urn:btih:${movie.infoHash}&dn=${movie.infoHash}',
          ),
          destinationDirectory: root.path,
          selectedFileIndices: [1],
        ),
      );
      await settleUntil(() => torrents.byHash.containsKey(movie.infoHash));
      final result = await start([movie])
          .read(libraryIntegrityProvider)
          .check(movie);
      expect(result.state, IntegrityState.unavailable);
      expect(result.message, contains('still downloading'));
    },
  );

  test('an info hash that is not one never names a resume file', () async {
    final movie = await entry(3);
    final hostile = LibraryEntry(
      item: movie.item,
      downloadId: movie.downloadId,
      release: TorrentRelease(
        source: TorrentSourceId.pirateBay,
        name: 'hostile',
        infoHash: '../../escape',
        magnet: movie.release.magnet,
        seeders: 1,
        sizeBytes: 1,
      ),
      fileIndex: 0,
      path: movie.path,
      addedAt: movie.addedAt,
    );
    expect(resumeFileOf(movie), isNotNull);
    expect(resumeFileOf(hostile), isNull);
    start([hostile], gated: true);
    final integrity = container!.read(libraryIntegrityProvider);
    (integrity as GatedIntegrity).gate.complete();
    final result = await integrity.check(hostile);
    expect(result.state, IntegrityState.unavailable);
  });

  test('recovery does not overwrite a file replaced meanwhile', () async {
    final movie = await entry(2);
    start([movie], gated: true);
    final integrity = container!.read(libraryIntegrityProvider);
    final recovery = integrity.recover(movie);
    final replaced = LibraryEntry(
      item: movie.item,
      downloadId: 'replacement',
      release: movie.release,
      fileIndex: movie.fileIndex,
      path: movie.path,
      addedAt: movie.addedAt,
    );
    await container!.read(libraryProvider.notifier).update(replaced);
    (integrity as GatedIntegrity).gate.complete();
    await expectLater(recovery, throwsStateError);
    expect(queue.items, isEmpty);
    expect(container!.read(libraryProvider).single.downloadId, 'replacement');
  });
}
