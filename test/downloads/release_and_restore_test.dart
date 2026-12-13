import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/downloads/torrents.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:test/test.dart';

import '../support/fake_download_torrents.dart';
import '../support/settle_downloads.dart' show settle, settleUntil;

void main() {
  late Directory root;
  late File file;
  late FakeTorrents torrents;
  late DownloadQueue queue;

  TorrentDownloadJob job(
    String title, {
    List<int> selection = const [1],
    Map<int, String> renames = const {},
  }) => TorrentDownloadJob(
    title: title,
    magnet: Uri.parse('magnet:?xt=urn:btih:$title&dn=$title'),
    destinationDirectory: root.path,
    selectedFileIndices: selection,
    renamedFiles: renames,
  );

  Future<void> start() async {
    queue = DownloadQueue(torrents, DownloadRepository(JsonFileStore(file)));
    await queue.initialize(
      const DownloadSettings(seedingMode: SeedingMode.disabled),
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-release-');
    file = File('${root.path}/queue.json');
    torrents = FakeTorrents();
  });

  tearDown(() async {
    final gate = torrents.releaseGate;
    if (gate != null && !gate.isCompleted) gate.complete();
    await settle();
    await queue.dispose();
    await root.delete(recursive: true);
  });

  test('a queue that failed to restore leaves its saved file alone', () async {
    const saved = '{"version": 99, "items": []}';
    await file.writeAsString(saved);
    queue = DownloadQueue(torrents, DownloadRepository(JsonFileStore(file)));
    await expectLater(
      queue.initialize(const DownloadSettings()),
      throwsFormatException,
    );
    await queue.flush();
    await queue.dispose();
    expect(await file.readAsString(), saved);
  });

  test('a repeated cancel waits for the pending release', () async {
    await start();
    final id = await queue.enqueue(job('film'));
    await settle();
    torrents.releaseGate = Completer<void>();
    final first = queue.cancel(id);
    await settle();
    var second = false;
    unawaited(queue.cancel(id).then((_) => second = true));
    await settle();
    expect(second, isFalse);
    torrents.releaseGate!.complete();
    await first;
    await settle();
    expect(second, isTrue);
    expect(torrents['film'].owners, isEmpty);
  });

  test('a release the engine refuses is reported and retried', () async {
    await start();
    final id = await queue.enqueue(job('film'));
    await settle();
    torrents.failRelease = true;
    await expectLater(queue.cancel(id), throwsA(isA<TorrentReleaseFailed>()));
    expect(torrents['film'].owners, isNotEmpty);
    torrents.failRelease = false;
    await queue.cancel(id);
    expect(torrents['film'].owners, isEmpty);
  });

  test('a job cancelled while waiting its turn is not queued', () async {
    await start();
    var cancelled = false;
    await queue.enqueue(job('first'));
    // Behind the commands already queued, cancelled before its turn.
    final waiting = queue.enqueue(job('second'), cancelled: () => cancelled);
    cancelled = true;
    await expectLater(waiting, throwsA(isA<EnqueueCancelled>()));
    expect(queue.items.map((i) => i.job.title), ['first']);
  });

  test('episodes of one pack share a single disk check', () async {
    await start();
    torrents.verificationGate = Completer<void>();
    await queue.enqueue(job('pack'));
    await queue.enqueue(job('pack'));
    await settle();
    torrents['pack'].done = 100;
    final tick = queue.tick();
    // The tick checks files on disk before verifying, so wait for real I/O.
    await settleUntil(() => torrents.verifications > 0);
    await settle();
    expect(torrents.verifications, 1);
    torrents.verificationGate!.complete();
    await tick;
    expect(queue.items.map((i) => i.status), [
      DownloadStatus.completed,
      DownloadStatus.completed,
    ]);
  });

  test('renames may only move the selected files', () async {
    await start();
    final id = await queue.enqueue(job('film', renames: {0: 'other.nfo'}));
    await settle();
    expect(queue.items.single.status, DownloadStatus.failed);
    expect(torrents['film'].renames, isEmpty);
    expect(queue.items.single.id, id);
  });

  test('a damaged backup still restores its healthy records', () async {
    Map<String, Object?> record(String id) => {
      'id': id,
      'job': job('film').toJson(),
      'status': 'paused',
      'files': [],
    };
    await file.writeAsString('{not json');
    await File('${file.path}.bak').writeAsString(
      jsonEncode({
        'version': 3,
        'items': [record('good'), record(''), 'junk'],
      }),
    );
    await start();
    expect(queue.items.map((i) => i.id), ['good']);
    final preserved = root.listSync().where(
      (f) => f.path.endsWith('.rejected'),
    );
    expect(preserved, hasLength(1));
  });
}
