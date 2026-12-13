import 'dart:async';
import 'dart:io';

import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:test/test.dart';

import '../support/fake_download_torrents.dart';
import '../support/settle_downloads.dart' show settle, settleUntil;

void main() {
  late Directory root;
  late FakeTorrents torrents;
  late DownloadQueue queue;
  late String id;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-completion-');
    torrents = FakeTorrents();
    queue = DownloadQueue(
      torrents,
      DownloadRepository(JsonFileStore(File('${root.path}/queue.json'))),
    );
    await queue.initialize(
      const DownloadSettings(seedingMode: SeedingMode.disabled),
    );
    // The player already owns all the file's data before Download is pressed.
    torrents.byHash['film'] = FakeTorrent()
      ..done = 100
      ..streaming = true
      ..owners.add('stream:1');
    id = await queue.enqueue(
      TorrentDownloadJob(
        title: 'film',
        magnet: Uri.parse('magnet:?xt=urn:btih:film&dn=film'),
        destinationDirectory: root.path,
        selectedFileIndices: [1],
      ),
    );
    await settle();
    torrents.verificationGate = Completer<void>();
  });

  tearDown(() async {
    if (!torrents.verificationGate!.isCompleted) {
      torrents.verificationGate!.complete();
      await settle();
    }
    await queue.dispose();
    await root.delete(recursive: true);
  });

  test('pause works while a fully fetched stream is being verified', () async {
    final tick = queue.tick();
    // The tick checks files on disk before verifying, so wait for real I/O.
    await settleUntil(() => torrents.verifications > 0);
    await settle();
    expect(torrents.verifications, 1);
    await queue.pause(id).timeout(const Duration(seconds: 1));
    expect(queue.items.single.status, DownloadStatus.paused);
    expect(torrents['film'].paused, contains(startsWith('download:$id:')));
    // The player's independent owner remains usable.
    expect(torrents.running('film'), isTrue);
    torrents.verificationGate!.complete();
    await tick;
    expect(queue.items.single.status, DownloadStatus.paused);
    expect(queue.items.single.seedingStartedAt, isNull);
    await queue.resume(id);
    await queue.tick();
    expect(queue.items.single.status, DownloadStatus.completed);
  });

  test('cancel during verification cannot be undone by its result', () async {
    final tick = queue.tick();
    await settle();
    await queue.cancel(id).timeout(const Duration(seconds: 1));
    torrents.verificationGate!.complete();
    await tick;
    expect(queue.items.single.status, DownloadStatus.cancelled);
    expect(torrents['film'].owners, {'stream:1'});
  });

  test('other queue commands run while verification is pending', () async {
    final tick = queue.tick();
    await settle();
    final other = await queue
        .enqueue(
          TorrentDownloadJob(
            title: 'other',
            magnet: Uri.parse('magnet:?xt=urn:btih:other&dn=other'),
            destinationDirectory: root.path,
            selectedFileIndices: [1],
          ),
        )
        .timeout(const Duration(seconds: 1));
    await settle();
    await queue.pause(other).timeout(const Duration(seconds: 1));
    torrents.verificationGate!.complete();
    await tick;
    expect(queue.items.last.status, DownloadStatus.paused);
  });
}
