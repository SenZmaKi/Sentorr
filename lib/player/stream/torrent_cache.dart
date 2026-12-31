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
part 'torrent_cache_clear.dart';
part 'torrent_cache_shared.dart';
part 'torrent_cache_eviction.dart';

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
    this.inUse,
    this.evictShared,
  });

  /// Whether a live native torrent saves into this folder, e.g. a parked
  /// or prepared session's temporary one.
  final bool Function(String directory)? inUse;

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
      // A prepared session may still write there; the trim below takes it
      // once its session closes, as for a failed removal.
      if ((active?.call(hash) ?? false) || !await _delete(previous.directory)) {
        _pendingShared.add(_sharedKey(previous));
        entries.insert(0, previous);
      }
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

  /// The bytes lowering the budget to [limit] would delete.
  Future<int> freedBy(int limit) => _serial(() async {
    final evicted = await _overBudget(await _read(), limit);
    return evicted.values.fold<int>(0, (sum, bytes) => sum + bytes);
  });

  Future<void> remember(
    String itemId,
    String directory,
    ReusableTorrent torrent,
    Uint8List metadata, {
    bool shared = false,
  }) => _serial(
    () => _remember(itemId, directory, torrent, metadata, shared: shared),
  );

  /// Reserves [infoHash]'s folder under [root] for a prepared session
  /// without marking it watched or evicting anything: an unclaimed
  /// preparation is the least recently used, first to go once released.
  /// Returns the folder name, or null when nothing is kept.
  Future<String?> reserve(String root, String infoHash) => _serial(() async {
    if (budget() <= 0) return null;
    final hash = infoHash.toLowerCase();
    final entries = await _read();
    if (!entries.any((e) => e.hash == hash && e.root == root)) {
      _pendingDelete.remove(_key(Directory(path.join(root, hash))));
      entries.add(_Entry(hash, root, DateTime.now(), const {}));
      await _write(entries);
    }
    return hash;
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
      _serial(() => _acquire(cached));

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

  Future<List<_Entry>> _read() async {
    final json = await index.read();
    final entries = json?['entries'];
    if (entries is! List) return [];
    final valid = <_Entry>[];
    for (final json in entries) {
      try {
        if (_Entry.fromJson(json) case final entry?) valid.add(entry);
      } on Object catch (error) {
        // One bad record must not block every new torrent session.
        _log.warning('Skipping a malformed kept torrent record: $error');
      }
    }
    return valid;
  }

  Future<void> _write(List<_Entry> entries) async {
    await index.write({
      'entries': [for (final e in entries) e.toJson()],
    });
    if (!_changes.isClosed) _changes.add(++_revision);
  }

  static String _key(Directory dir) => path.normalize(path.absolute(dir.path));

  /// False when the folder could not be removed; a pinned one counts as
  /// removed, since its release deletes it.
  Future<bool> _delete(Directory dir) async {
    final key = _key(dir);
    if (_pins.containsKey(key)) {
      _pendingDelete.add(key);
      return true;
    }
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      return true;
    } on FileSystemException catch (error) {
      _log.warning('Could not remove ${dir.path}', error);
      return false;
    }
  }

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}
