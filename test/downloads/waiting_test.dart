import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/downloads/rules.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

import '../support/fake_download_torrents.dart';
import '../support/settle_downloads.dart' show settle;

void main() {
  late Directory root;
  late FakeTorrents torrents;
  late DownloadQueue queue;

  Future<void> start(DownloadSettings settings) async {
    root = await Directory.systemTemp.createTemp('sentorr-waiting-');
    torrents = FakeTorrents();
    queue = DownloadQueue(
      torrents,
      DownloadRepository(JsonFileStore(File('${root.path}/queue.json'))),
    );
    await queue.initialize(settings);
    addTearDown(() async {
      await queue.dispose();
      await root.delete(recursive: true);
    });
  }

  Future<String> enqueue(String title, {bool background = false}) async {
    final id = await queue.enqueue(
      TorrentDownloadJob(
        title: title,
        magnet: Uri.parse('magnet:?xt=urn:btih:$title&dn=$title'),
        destinationDirectory: root.path,
        selectedFileIndices: [1],
        background: background,
      ),
    );
    await settle();
    return id;
  }

  DownloadItem item(String title) =>
      queue.items.firstWhere((i) => i.job.title == title);

  test('a queued download says what it waits for', () async {
    await start(
      const DownloadSettings(
        maxActiveDownloads: 1,
        seedingMode: SeedingMode.disabled,
      ),
    );
    await enqueue('first');
    await enqueue('second');
    await enqueue('auto', background: true);
    await queue.tick();
    expect(item('first').detail, isNull);
    expect(item('second').detail, DownloadDetail.waitsForSlot);
    expect(item('auto').detail, DownloadDetail.waitsForDownloads);
    await queue.holdBackground('mobileData');
    expect(item('auto').detail, DownloadDetail.waitsForWifi);
    await queue.holdBackground('offline');
    expect(item('auto').detail, DownloadDetail.waitsForInternet);
    expect(item('second').detail, DownloadDetail.waitsForSlot);
  });

  test('a stalled download lets the next one run beside it', () async {
    await start(
      const DownloadSettings(
        maxActiveDownloads: 1,
        seedingMode: SeedingMode.disabled,
      ),
    );
    var clock = DateTime(2026);
    queue.now = () => clock;
    await enqueue('dead');
    await enqueue('healthy');
    await queue.tick();
    expect(item('healthy').status, DownloadStatus.queued);

    clock = clock.add(DownloadQueue.stallAfter);
    await queue.tick();
    expect(item('dead').status, DownloadStatus.downloading);
    expect(item('dead').detail, DownloadDetail.stalled);
    expect(torrents.running('dead'), isTrue);
    expect(item('healthy').status, DownloadStatus.downloading);

    // Moving again, it takes its slot back.
    torrents['dead'].done = 10;
    await queue.tick();
    expect(item('dead').detail, isNull);
    expect(item('healthy').status, DownloadStatus.queued);
  });

  test('sharing one download can be stopped, its file kept', () async {
    await start(const DownloadSettings(seedingMode: SeedingMode.indefinitely));
    final id = await enqueue('film');
    torrents['film'].done = 100;
    await queue.tick();
    await settle();
    await queue.tick();
    expect(item('film').status, DownloadStatus.seeding);
    await queue.stopSharing(id);
    await settle();
    expect(item('film').status, DownloadStatus.completed);
    expect(item('film').hasFinishedDownloading, isTrue);
    await queue.tick();
    expect(item('film').status, DownloadStatus.completed);
  });

  test("a pack's rates count once and mark its torrent as shared", () {
    DownloadItem at(String id, String hash) => DownloadItem(
      id: id,
      job: TorrentDownloadJob(
        title: id,
        magnet: Uri.parse('magnet:?xt=urn:btih:$hash'),
        destinationDirectory: '/d',
      ),
      infoHash: hash,
      status: DownloadStatus.downloading,
    ).copyWith(downloadBytesPerSecond: 100);
    final items = [at('1', 'a'), at('2', 'a'), at('3', 'b')];
    expect(
      perTorrent(items).fold(0.0, (n, i) => n + i.downloadBytesPerSecond),
      200,
    );
    expect(sharedTorrents(items), {'a'});
  });
}
