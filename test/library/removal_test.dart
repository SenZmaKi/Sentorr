import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/downloads/torrents.dart';
import 'package:sentorr/library/integrity.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/queue_reconciliation.dart';
import 'package:sentorr/library/torrent_guard.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/served_files.dart';

import '../support/settle_downloads.dart' show settle;
import '../support/fake_download_torrents.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

class _Metadata extends LibraryIntegrity {
  _Metadata(super.ref);

  @override
  Future<Uint8List?> metadata(LibraryEntry entry) async => Uint8List(1);
}

void main() {
  late Directory root;
  late FakeTorrents torrents;
  late DownloadQueue queue;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-removal-');
    torrents = FakeTorrents()..savePath = root.path;
    queue = DownloadQueue(
      torrents,
      DownloadRepository(JsonFileStore(File('${root.path}/queue.json'))),
    );
    await queue.initialize(
      const DownloadSettings(seedingMode: SeedingMode.disabled),
    );
  });
  tearDown(() async {
    torrents.failRelease = false;
    await settle();
    await queue.dispose();
    await root.delete(recursive: true);
  });

  ProviderContainer start(List<LibraryEntry> library) {
    final c = ProviderContainer(
      overrides: [
        ...libraryOverrides(library),
        internetProbeProvider.overrideWithValue(() async => false),
        downloadQueueProvider.overrideWithValue(queue),
        downloadsDirectoryProvider.overrideWithValue(root.path),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        libraryIntegrityProvider.overrideWith(_Metadata.new),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// A movie whose download is [downloadId], file [n].mkv in the root.
  Future<LibraryEntry> movie(int n, {String? downloadId}) async {
    final file = File(p.join(root.path, 'Title $n', 'Title $n.mkv'));
    await file.create(recursive: true);
    return LibraryEntry(
      item: PlaybackItem(title: fakeTitle(n)),
      downloadId: downloadId ?? 'cleared-$n',
      release: fakeRelease(n),
      fileIndex: 1,
      path: file.path,
      addedAt: DateTime(2026),
    );
  }

  /// Queues a download of [entry]'s torrent, held by the fake engine.
  Future<LibraryEntry> downloading(LibraryEntry entry) async {
    final id = await queue.enqueue(
      TorrentDownloadJob(
        title: entry.infoHash,
        magnet: Uri.parse(
          'magnet:?xt=urn:btih:${entry.infoHash}&dn=${entry.infoHash}',
        ),
        destinationDirectory: entry.saveDirectory,
        selectedFileIndices: [1],
        renamedFiles: {1: entry.savedName},
      ),
    );
    await settle();
    return LibraryEntry(
      item: entry.item,
      downloadId: id,
      release: entry.release,
      fileIndex: entry.fileIndex,
      path: entry.path,
      addedAt: entry.addedAt,
    );
  }

  test('deleting waits for a check hashing the same torrent', () async {
    final entry = await movie(1);
    final c = start([entry]);
    final guard = c.read(torrentGuardProvider);
    final hashing = Completer<void>();
    final check = guard.check(entry.infoHash, () => hashing.future);
    var removed = false;
    final removal = c
        .read(libraryProvider.notifier)
        .remove(entry.id)
        .then((_) => removed = true);
    await settle();
    expect(removed, isFalse);
    expect(File(entry.path).existsSync(), isTrue);
    // No new check starts on files being deleted.
    final refused = await c.read(libraryIntegrityProvider).check(entry);
    expect(refused.state, IntegrityState.unavailable);
    expect(refused.message, contains('being deleted'));
    hashing.complete();
    await check;
    await removal;
    expect(File(entry.path).existsSync(), isFalse);
    expect(c.read(libraryProvider), isEmpty);
  });

  test('a torrent the engine does not let go keeps its file', () async {
    final entry = await downloading(await movie(2));
    final c = start([entry]);
    torrents.failRelease = true;
    await expectLater(
      c.read(libraryProvider.notifier).remove(entry.id),
      throwsA(isA<TorrentReleaseFailed>()),
    );
    expect(File(entry.path).existsSync(), isTrue);
    expect(c.read(libraryProvider).single.id, entry.id);
    // Retrying once the engine lets go deletes it.
    torrents.failRelease = false;
    await c.read(libraryProvider.notifier).remove(entry.id);
    expect(File(entry.path).existsSync(), isFalse);
    expect(c.read(libraryProvider), isEmpty);
  });

  test('a file a stream reads is deleted once it stops', () async {
    final entry = await downloading(await movie(3));
    final c = start([entry]);
    // The download is already gone; a stream still holds the torrent.
    await queue.cancel(entry.downloadId);
    torrents.savePath = entry.saveDirectory;
    torrents[entry.infoHash]
      ..owners.add('stream')
      ..streaming = true;
    final library = c.read(libraryProvider.notifier);
    await library.remove(entry.id);
    expect(File(entry.path).existsSync(), isTrue);
    expect(c.read(libraryProvider).single.id, entry.id);
    torrents[entry.infoHash].streaming = false;
    await library.removeDeferred();
    expect(File(entry.path).existsSync(), isFalse);
    expect(c.read(libraryProvider), isEmpty);
  });

  test('startup cancels downloads no library entry owns', () async {
    final owned = await downloading(await movie(4));
    final orphan = await downloading(await movie(5));
    final c = start([owned]);
    await c.read(queueReconciliationProvider).run();
    final status = {for (final d in queue.items) d.id: d.status};
    expect(status[orphan.downloadId], DownloadStatus.cancelled);
    expect(status[owned.downloadId], isNot(DownloadStatus.cancelled));
    expect(File(orphan.path).existsSync(), isFalse);
    expect(File(owned.path).existsSync(), isTrue);
  });

  test('a file waiting to be deleted can be kept after all', () async {
    final entry = await movie(7);
    final c = start([entry]);
    final library = c.read(libraryProvider.notifier);
    final served = c.read(servedFilesProvider);
    final reading = Completer<void>();
    final read = served.during(entry.path, () => reading.future);
    await library.remove(entry.id);
    expect(
      c.read(pendingRemovalsProvider)[entry.id]!.waitsFor,
      'a paired device is reading it',
    );
    library.keep(entry.id);
    expect(c.read(pendingRemovalsProvider), isEmpty);
    reading.complete();
    await read;
    await library.removeDeferred();
    expect(File(entry.path).existsSync(), isTrue);
    expect(c.read(libraryProvider), hasLength(1));
  });
}
