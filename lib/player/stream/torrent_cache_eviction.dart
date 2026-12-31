part of 'torrent_cache.dart';

/// Eviction, payload checks and pins behind [TorrentCache]'s serialized
/// operations; each runs inside the cache's queue.
extension _TorrentCacheEviction on TorrentCache {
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
    final sizes = await _overBudget(
      entries,
      budget(),
      playing: playing,
      reserve: reserve,
    );
    for (final e in sizes.keys) {
      _log.info('Evicting kept torrent ${e.hash} from ${e.root}');
      if (await _deleteEntry(e)) entries.remove(e);
    }
    return sizes.isNotEmpty;
  }

  /// What [_trim] evicts for [entries] to fit [limit], with their sizes.
  Future<Map<_Entry, int>> _overBudget(
    List<_Entry> entries,
    int limit, {
    String? playing,
    int reserve = 0,
  }) async {
    // A live native session still writes into its folder, kept or shared,
    // e.g. a prepared next episode that playback has not pinned yet.
    bool held(_Entry e) =>
        e.hash == playing ||
        _pins.containsKey(TorrentCache._key(e.directory)) ||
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
      if (_pendingShared.contains(_sharedKey(e)) || oversized(e)) {
        evicted.add(e);
        if (!oversized(e)) total -= sizes[e]!;
      } else if (total > limit) {
        evicted.add(e);
        total -= sizes[e]!;
      }
    }
    return {for (final e in evicted) e: sizes[e]!};
  }

  Future<void> _remember(
    String itemId,
    String directory,
    ReusableTorrent torrent,
    Uint8List metadata, {
    bool shared = false,
  }) async {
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
  }

  Future<Future<void> Function()?> _acquire(CachedTorrent cached) async {
    final valid = (await _read()).any(
      (entry) => path.equals(entry.directory.path, cached.directory),
    );
    if (!valid || !await Directory(cached.directory).exists()) return null;
    final key = TorrentCache._key(Directory(cached.directory));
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
  }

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
}
