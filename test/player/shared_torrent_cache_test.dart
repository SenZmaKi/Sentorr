import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/stream/reusable_torrent.dart';
import 'package:sentorr/player/stream/torrent_cache.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:torrent_stream/torrent_stream.dart';

void main() {
  late Directory root, downloads;
  late TorrentCache cache;
  late JsonFileStore index;
  late int budget;
  var active = false;
  String hash(int n) => n.toRadixString(16).padLeft(40, '0');
  ReusableTorrent torrent(int n, int file) => ReusableTorrent(
    TorrentRelease(
      source: TorrentSourceId.bitsearch,
      name: 'Pack',
      infoHash: hash(n),
      magnet: Uri.parse('magnet:?xt=urn:btih:${hash(n)}'),
      seeders: 1,
      sizeBytes: 100,
    ),
    file,
    'episode$file.mkv',
    100,
  );
  setUp(() async {
    root = await Directory.systemTemp.createTemp('shared-stream-cache-');
    downloads = await Directory('${root.path}/Downloads/Show')
        .create(recursive: true);
    await File('${downloads.path}/episode5.mkv')
        .writeAsBytes(List.filled(1000, 5));
    await File('${downloads.path}/notes.txt').writeAsString('unrelated');
    budget = 250;
    active = false;
    index = JsonFileStore(File('${root.path}/index.json'));
    cache = TorrentCache(index, budget: () => budget, active: (_) => active);
  });
  tearDown(() async {
    await cache.close();
    await root.delete(recursive: true);
  });

  Future<void> watch(int n, int file) async {
    final journal = StreamFiles(() => downloads.path, hash(n));
    await journal.record(file, 'episode$file.mkv');
    await File('${downloads.path}/episode$file.mkv')
        .writeAsBytes(List.filled(100, file));
    await cache.remember(
      'tt$file',
      downloads.path,
      torrent(n, file),
      Uint8List.fromList([n]),
      shared: true,
    );
  }

  test('closing below the cap retains streamed siblings and counts only their bytes', () async {
    await watch(1, 6);
    await cache.reconcile(const []); // The last native owner has released it.
    await cache.trim();
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
    expect(await cache.size([root.path]), 100);
    expect((await cache.find('tt6'))?.directory, downloads.path);
    final reopened = TorrentCache(index, budget: () => budget);
    expect(await reopened.sharedDirectoryFor(hash(1)), downloads.path);
    expect(await reopened.size([root.path]), 100);
    expect(await reopened.find('tt6'), isNotNull);
    await reopened.close();
  });

  test('exceeding the cap evicts the oldest shared stream, preserving saved episodes', () async {
    await watch(1, 6);
    await watch(2, 7);
    await watch(3, 8);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isFalse);
    expect(await File('${downloads.path}/episode7.mkv').exists(), isTrue);
    expect(await File('${downloads.path}/episode8.mkv').exists(), isTrue);
    expect(await File('${downloads.path}/episode5.mkv').length(), 1000);
    expect(
      await File('${downloads.path}/notes.txt').readAsString(),
      'unrelated',
    );
    expect(await cache.size([root.path]), 200);
  });

  test(
    'a new watch updates recency; a cache hit does not lose shared ownership',
    () async {
      await watch(1, 6);
      await watch(2, 7);
      await watch(1, 6);
      await watch(3, 8);
      expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
      expect(await File('${downloads.path}/episode7.mkv').exists(), isFalse);
      expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
    },
  );

  test('lowering the cap waits for native release before evicting', () async {
    active = true;
    await watch(1, 6);
    budget = 50;
    await cache.trim();
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
    active = false;
    await cache.reconcile(const []);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isFalse);
    expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
  });

  test(
    'zero cap keeps a live stream safe and removes it after release',
    () async {
      active = true;
      budget = 0;
      await watch(1, 6);
      expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
      active = false;
      await cache.reconcile(const []);
      expect(await File('${downloads.path}/episode6.mkv').exists(), isFalse);
      expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
    },
  );

  test('explicit clear honors a shared lease without deleting the Downloads folder', () async {
    await watch(1, 6);
    final release = await cache.acquire((
      torrent: torrent(1, 6),
      directory: downloads.path,
    ));
    expect(release, isNotNull);
    await cache.clear([root.path]);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
    await release!();
    expect(await File('${downloads.path}/episode6.mkv').exists(), isFalse);
    expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
    expect(await File('${downloads.path}/notes.txt').exists(), isTrue);
  });

  test('saving a streamed episode transfers it out of cache accounting and eviction', () async {
    await watch(1, 6);
    await StreamFiles(() => downloads.path, hash(1)).keep({6});
    expect(await cache.size([root.path]), 0);
    expect(await cache.find('tt6'), isNull);
    budget = 0;
    await cache.clear([root.path]);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
    expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
  });

  test(
    'metadata for multiple torrents in one download folder stays distinct',
    () async {
      await watch(1, 6);
      await watch(2, 7);
      expect(
        await cachedTorrentMetadata(
          downloads.path,
          hash: hash(1),
        ).readAsBytes(),
        [1],
      );
      expect(
        await cachedTorrentMetadata(
          downloads.path,
          hash: hash(2),
        ).readAsBytes(),
        [2],
      );
    },
  );
  test('promotion moves cache accounting from its old folder to the shared journal', () async {
    final old = '${root.path}/${hash(1)}';
    await cache.use(root.path, hash(1));
    await Directory(old).create();
    final source = await File('$old/episode6.mkv')
        .writeAsBytes(List.filled(100, 6));
    await cache.remember('tt6', old, torrent(1, 6), Uint8List.fromList([1]));
    await source.rename('${downloads.path}/episode6.mkv');
    await StreamFiles(
      () => downloads.path,
      hash(1),
    ).record(6, 'episode6.mkv', moved: true);
    active = true;
    await cache.reconcile([
      TorrentSnapshot(
        infoHash: hash(1),
        savePath: downloads.path,
        storage: TorrentStorage.kept,
      ),
    ]);
    expect(await cache.directoryFor(hash(1)), downloads.path);
    expect(await cache.sharedDirectoryFor(hash(1)), downloads.path);
    expect(await cache.size([root.path]), 100);
    expect(await cache.find('tt6'), isNotNull);
    expect(await Directory(old).exists(), isFalse);
    active = false;
    await cache.reconcile(const []);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
  });

  test('native eviction racing a new owner leaves the shared entry available for retry', () async {
    await watch(1, 6);
    var accepted = false;
    final guarded = TorrentCache(
      index,
      budget: () => 0,
      evictShared: (hash, dir) async {
        if (!accepted) return false;
        await evictSharedStreamFiles(hash, dir);
        return true;
      },
    );
    await guarded.trim();
    expect(await guarded.find('tt6'), isNotNull);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isTrue);
    accepted = true;
    await guarded.trim();
    expect(await guarded.find('tt6'), isNull);
    expect(await File('${downloads.path}/episode6.mkv').exists(), isFalse);
    expect(await File('${downloads.path}/episode5.mkv').exists(), isTrue);
    await guarded.close();
  });
}
