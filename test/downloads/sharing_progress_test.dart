import 'dart:async';
import 'dart:io';

import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_download_torrents.dart';
import '../support/settle_downloads.dart' show settle, settleUntil;

void main() {
  late Directory root;
  late FakeTorrents torrents;
  late DownloadQueue queue;

  Future<void> start(DownloadSettings settings) async {
    queue = DownloadQueue(
      torrents,
      DownloadRepository(JsonFileStore(File('${root.path}/queue.json'))),
    );
    await queue.initialize(settings);
  }

  Future<String> enqueue(String title) async {
    final id = await queue.enqueue(
      TorrentDownloadJob(
        title: title,
        magnet: Uri.parse('magnet:?xt=urn:btih:$title&dn=$title'),
        destinationDirectory: root.path,
        selectedFileIndices: [1],
      ),
    );
    await settle();
    return id;
  }

  DownloadItem item(String id) => queue.items.firstWhere((i) => i.id == id);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-sharing-');
    torrents = FakeTorrents();
  });

  tearDown(() async {
    final gate = torrents.verificationGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    await settle();
    await queue.dispose();
    await root.delete(recursive: true);
  });

  test('progress keeps updating while a finished file is verified', () async {
    await start(const DownloadSettings(seedingMode: SeedingMode.disabled));
    final film = await enqueue('film');
    final other = await enqueue('other');
    torrents.verificationGate = Completer<void>();
    torrents['film'].done = 100;
    final checking = queue.tick();
    // The tick checks files on disk before verifying, so wait for real I/O.
    await settleUntil(() => torrents.verifications > 0);
    await settle();
    expect(torrents.verifications, 1);

    torrents['other'].done = 40;
    await queue.tick().timeout(const Duration(seconds: 1));
    expect(item(other).downloadedBytes, 40);
    await queue.tick().timeout(const Duration(seconds: 1));
    // Later ticks join the pending check instead of starting another.
    expect(torrents.verifications, 1);
    expect(item(film).status, DownloadStatus.downloading);

    torrents.verificationGate!.complete();
    await checking;
    expect(item(film).status, DownloadStatus.completed);
  });

  test('uploads count from when the download joins a shared torrent', () async {
    await start(const DownloadSettings(seedingMode: SeedingMode.disabled));
    // A stream already shared 500 bytes of this torrent.
    torrents.byHash['film'] = FakeTorrent()
      ..uploaded = 500
      ..owners.add('stream:1');
    final id = await enqueue('film');
    await queue.tick();
    expect(item(id).uploadedBytes, 0);
    torrents['film'].uploaded = 600;
    await queue.tick();
    expect(item(id).uploadedBytes, 100);
  });

  group('a sharing download', () {
    const files = [
      TorrentStreamFile(index: 1, path: 'f.mkv', length: 100, isPadFile: false),
    ];
    late String id;

    setUp(() async {
      await start(
        const DownloadSettings(seedingMode: SeedingMode.indefinitely),
      );
      id = await enqueue('film');
      torrents['film'].done = 100;
      await queue.tick();
      expect(item(id).status, DownloadStatus.seeding);
    });

    test('keeps sharing while its files are rechecked', () async {
      torrents['film']
        ..done = 0
        ..files = files
        ..state = TorrentTransferState.checkingFiles;
      await queue.tick();
      expect(item(id).status, DownloadStatus.seeding);
      expect(item(id).progress, 1);
    });

    test('stops instead of fetching files deleted from disk', () async {
      torrents['film']
        ..done = 0
        ..files = files
        ..received = 10
        ..state = TorrentTransferState.downloading;
      await queue.tick();
      expect(item(id).status, DownloadStatus.failed);
      expect(item(id).seedingStartedAt, isNull);
      expect(item(id).downloadedBytes, 0);
      expect(torrents['film'].owners, isEmpty);
      // Retrying downloads the missing data instead of sharing again.
      await queue.resume(id);
      await settle();
      expect(item(id).status, DownloadStatus.downloading);
    });
  });
}
