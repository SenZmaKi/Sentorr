import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:torrent_stream/torrent_stream.dart';

import '../../shared/persistence/directory_size.dart';
import '../../shared/persistence/json_file_store.dart';

import '../../torrents/models.dart';
import 'reusable_torrent.dart';

part 'torrent_cache_entry.dart';
part 'torrent_cache_shared.dart';

final _log = Logger('sentorr.player.cache');

/// Keeps the files of recently watched torrents within a byte budget, so
/// watching one again starts from what was already downloaded. Each lives
/// in a folder named after its info hash under the torrent folder in use
/// when it was watched; the least recently watched go first. Only folders
/// it recorded, and sessions' leftover temporary folders, are ever deleted.
class TorrentCache {
  TorrentCache(
    this.index, {
    required this.budget,
    this.active,
    this.evictShared,
  });

  final Future<bool> Function(String hash, String directory)? evictShared;

  /// Native storage must be released before evicting files from a mixed folder.
  final bool Function(String hash)? active;
  final _pendingShared = <String>{};

  /// Prefix the streaming engine gives sessions that keep nothing.
  static const temporaryPrefix = 'torrent-stream-';

  final JsonFileStore index;

  /// Bytes kept torrents may take; zero keeps none.
  final int Function() budget;
  final _changes = StreamController<int>.broadcast();
  var _revision = 0;
  Stream<int> get changes => _changes.stream;
  Future<void> close() => _serial(() => _changes.close());
  Future<void> _tail = Future.value();

  /// Marks [infoHash] watched under [root] and removes kept torrents the
  /// budget no longer fits. Returns the folder name the session should
  /// keep, or null when the budget is zero and nothing is kept.
  Future<String?> use(String root, String infoHash) => _serial(() async {
    final entries = await _read();
    final hash = infoHash.toLowerCase();
    final keep = budget() > 0;
    final previous = entries
        .where((e) => e.hash == hash && e.root == root)
        .firstOrNull;
    entries.remove(previous);
    if (keep) {
      _pendingDelete.remove(_key(Directory(path.join(root, hash))));
      final entry = _Entry(
        hash,
        root,
        DateTime.now(),
        previous?.items ?? const {},
      );
      // Watched again after a clear deferred it: keep it after all.
      _pendingShared.remove(_sharedKey(entry));
      entries.insert(0, entry);
    } else if (previous != null) {
      await _delete(previous.directory);
    }
    await _trim(entries, playing: keep ? hash : null);
    await _write(entries);
    return keep ? hash : null;
  });

  /// Removes kept torrents the budget no longer fits, e.g. after it was
  /// lowered.
  Future<void> trim() => _serial(() async {
    final entries = await _read();
    if (await _trim(entries)) await _write(entries);
  });

  /// Evicts from [entries], least recently watched first, until what is
  /// kept fits the budget, and any torrent too big to keep on its own.
  /// [playing] counts as [reserve] bytes at least, the size of its file,
  /// so the budget holds while it downloads. It and pinned folders stay
  /// for now; one too big for the budget goes once released. Returns
  /// whether any went.
  Future<bool> _trim(
    List<_Entry> entries, {
    String? playing,
    int reserve = 0,
  }) async {
    final limit = budget();
    // A live native session still writes into its folder, kept or shared,
    // e.g. a prepared next episode that playback has not pinned yet.
    bool held(_Entry e) =>
        e.hash == playing ||
        _pins.containsKey(_key(e.directory)) ||
        (active?.call(e.hash) ?? false);
    final sizes = <_Entry, int>{};
    for (final e in entries) {
      final size = await _entrySize(e);
      sizes[e] = e.hash == playing && reserve > size ? reserve : size;
    }
    // Too big to keep on their own: they go whatever else is kept.
    bool oversized(_Entry e) => sizes[e]! > limit;
    var total = 0;
    for (final e in entries) {
      if (!oversized(e)) total += sizes[e]!;
    }
    final evicted = <_Entry>[];
    for (final e in entries.reversed) {
      if (held(e)) continue;
      if (_pendingShared.contains(_sharedKey(e)) ||
          oversized(e)) {
        evicted.add(e);
        if (!oversized(e)) total -= sizes[e]!;
      } else if (total > limit) {
        evicted.add(e);
        total -= sizes[e]!;
      }
    }
    for (final e in evicted) {
      _log.info('Evicting kept torrent ${e.hash} from ${e.root}');
      if (await _deleteEntry(e)) entries.remove(e);
    }
    return evicted.isNotEmpty;
  }

  Future<void> remember(
    String itemId,
    String directory,
    ReusableTorrent torrent,
    Uint8List metadata, {
    bool shared = false,
  }) => _serial(() async {
    final entries = await _read();
    final hash = torrent.release.infoHash.toLowerCase();
    var entry = entries
        .where(
          (e) => e.hash == hash && path.equals(e.directory.path, directory),
        )
        .firstOrNull;
    if (shared) entry = await _share(entries, hash, directory);
    if (entry == null || !await entry.directory.exists()) return;
    await cachedTorrentMetadata(
      directory,
      hash: hash,
      shared: shared,
    ).writeAsBytes(metadata);
    entries.remove(entry);
    entries.insert(
      0,
      _Entry(entry.hash, entry.root, DateTime.now(), {
        ...entry.items,
        itemId: torrent,
      }, sharedDirectory: entry.sharedDirectory),
    );
    // The file playing is known now: make room for all of it.
    await _trim(entries, playing: entry.hash, reserve: torrent.size);
    await _write(entries);
  });

  Future<CachedTorrent?> find(String itemId, {TorrentRelease? previous}) =>
      _serial(() async {
        for (final entry in await _read()) {
          final torrent =
              entry.items[itemId] ??
              (entry.hash == previous?.infoHash.toLowerCase()
                  ? ReusableTorrent(previous!, null, null, previous.sizeBytes)
                  : null);
          if (torrent != null && await _hasPayload(entry, torrent)) {
            return (torrent: torrent, directory: entry.directory.path);
          }
        }
        return null;
      });

  Future<List<CachedTorrent>> saved() => _serial(
    () async => [
      for (final entry in await _read())
        for (final torrent in entry.items.values)
          if (await _hasPayload(entry, torrent))
            (torrent: torrent, directory: entry.directory.path),
    ],
  );

  Future<String?> directoryFor(String hash) => _serial(() async {
    for (final entry in await _read()) {
      if (entry.hash == hash.toLowerCase() && await entry.directory.exists()) {
        return entry.directory.path;
      }
    }
    return null;
  });

  final _pins = <String, int>{};
  final _pendingDelete = <String>{};

  /// Pin a cache folder while a verified-byte server is using it. Eviction
  /// removes its offer immediately and defers disk deletion until release.
  Future<Future<void> Function()?> acquire(CachedTorrent cached) =>
      _serial(() async {
        final valid = (await _read()).any(
          (entry) => path.equals(entry.directory.path, cached.directory),
        );
        if (!valid || !await Directory(cached.directory).exists()) return null;
        final key = _key(Directory(cached.directory));
        _pins[key] = (_pins[key] ?? 0) + 1;
        var released = false;
        return () => _serial(() async {
          if (released) return;
          released = true;
          final count = _pins[key]! - 1;
          if (count > 0) {
            _pins[key] = count;
            return;
          }
          _pins.remove(key);
          if (_pendingDelete.remove(key)) await _delete(Directory(key));
          // Released, a torrent too big for the budget can go.
          final entries = await _read();
          if (await _trim(entries)) await _write(entries);
        });
      });

  /// Serialize reuse with eviction and manual cache clearing. Recheck after
  /// confirmation, since the cache can change while the prompt is open.
  Future<bool> reuse(
    CachedTorrent cached,
    Future<void> Function() save, {
    bool requirePayload = true,
  }) => _serial(() async {
    final entries = await _read();
    final entry = entries
        .where(
          (e) =>
              path.equals(e.directory.path, cached.directory) &&
              e.hash == cached.torrent.release.infoHash.toLowerCase(),
        )
        .firstOrNull;
    if (entry == null ||
        (requirePayload && !await _hasPayload(entry, cached.torrent))) {
      return false;
    }
    await save();
    return true;
  });

  Future<bool> _hasPayload(_Entry entry, ReusableTorrent torrent) async {
    final dir = entry.directory.path;
    if (entry.shared) {
      final paths = await StreamFiles(() => dir, entry.hash).paths();
      if (torrent.fileIndex == null ||
          paths[torrent.fileIndex] != torrent.filePath) {
        return false;
      }
    }
    if (torrent.filePath case final filePath?) {
      if (!await cachedTorrentMetadata(dir, hash: entry.hash).exists()) {
        return false;
      }
      final file = path.normalize(path.join(dir, filePath));
      if (path.isWithin(dir, file) && await File(file).exists()) return true;
    }
    if (!await entry.directory.exists()) return false;
    // A hybrid torrent's partfile can use its v2 hash.
    return entry.directory
        .list(recursive: torrent.filePath == null, followLinks: false)
        .any(
          (child) =>
              child is File &&
              (path.extension(child.path) == '.parts' ||
                  (torrent.filePath == null &&
                      !path.basename(child.path).startsWith('.'))),
        );
  }

  /// Bytes on disk for kept torrents and leftovers under [roots].
  Future<int> size(Iterable<String> roots) => _serial(() async {
    var total = 0;
    for (final e in await _read()) {
      if (e.shared) total += await _entrySize(e);
    }
    for (final d in await _folders(roots)) {
      total += await directorySize(d);
    }
    return total;
  });

  /// Deletes every kept torrent and leftover under [roots].
  Future<void> clear(Iterable<String> roots) => _serial(() async {
    final entries = await _read();
    final deferred = <_Entry>[];
    for (final e in entries) {
      final live = active?.call(e.hash) ?? false;
      // A pinned plain folder is deleted on release; a live one waits for
      // the next trim after its session closes.
      if (!e.shared && !live) continue;
      if (live ||
          _pins.containsKey(_key(e.directory)) ||
          !await _deleteEntry(e)) {
        _pendingShared.add(_sharedKey(e));
        deferred.add(e);
      }
    }
    final skip = {
      for (final e in deferred)
        if (!e.shared) _key(e.directory),
    };
    final folders = [
      for (final d in await _folders(roots))
        if (!skip.contains(_key(d))) d,
    ];
    _log.info(
      'Clearing ${folders.length} kept torrent folders'
      '${deferred.isEmpty ? '' : '; ${deferred.length} in use wait'}',
    );
    for (final d in folders) {
      await _delete(d);
    }
    await _write(deferred);
  });

  Future<List<_Entry>> _read() async {
    final json = await index.read();
    final entries = json?['entries'];
    if (entries is! List) return [];
    return [...entries.map(_Entry.fromJson).nonNulls];
  }

  Future<void> _write(List<_Entry> entries) async {
    await index.write({
      'entries': [for (final e in entries) e.toJson()],
    });
    if (!_changes.isClosed) _changes.add(++_revision);
  }

  static String _key(Directory dir) => path.normalize(path.absolute(dir.path));

  Future<void> _delete(Directory dir) async {
    final key = _key(dir);
    if (_pins.containsKey(key)) {
      _pendingDelete.add(key);
      return;
    }
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException catch (error) {
      _log.warning('Could not remove ${dir.path}', error);
    }
  }

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}
