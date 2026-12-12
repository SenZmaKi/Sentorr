part of 'torrent_cache.dart';

/// Streams can share a season pack's physical folder with saved downloads.
/// Only the engine's per-file journal belongs to the streaming cache there.
extension _SharedTorrentCache on TorrentCache {
  String _sharedKey(_Entry e) => '${e.hash}:${e.directory.path}';

  Future<int> _entrySize(_Entry e) async {
    if (!e.shared) return directorySize(e.directory);
    return StreamFiles(() => e.directory.path, e.hash).size();
  }

  Future<bool> _deleteEntry(_Entry e) async {
    if (!e.shared) {
      if (!await _delete(e.directory)) return false;
      _pendingShared.remove(_sharedKey(e));
      return true;
    }
    final dir = e.directory.path;
    if (evictShared != null) {
      if (!await evictShared!(e.hash, dir)) return false;
    } else {
      await evictSharedStreamFiles(e.hash, dir);
    }
    final metadata = cachedTorrentMetadata(dir, hash: e.hash, shared: true);
    if (await metadata.exists()) await metadata.delete();
    _pendingShared.remove(_sharedKey(e));
    return true;
  }

  Future<List<Directory>> _folders(Iterable<String> roots) async {
    final shared = {
      for (final e in await _read())
        if (e.shared) TorrentCache._key(e.directory),
    };
    final kept = {
      for (final e in await _read())
        if (!e.shared) path.normalize(path.absolute(e.directory.path)),
      ..._pins.keys.where((key) => !shared.contains(key)),
    }.map(Directory.new).toList();
    final leftovers = <Directory>[];
    for (final root in {...roots, for (final d in kept) d.parent.path}) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      await for (final child in dir.list(followLinks: false)) {
        if (child is Directory &&
            path
                .basename(child.path)
                .startsWith(TorrentCache.temporaryPrefix)) {
          leftovers.add(child);
        }
      }
    }
    return [...kept, ...leftovers];
  }

  Future<_Entry> _share(
    List<_Entry> entries,
    String hash,
    String directory,
  ) async {
    final previous = entries.where((e) => e.hash == hash).firstOrNull;
    if (previous?.shared == true &&
        path.equals(previous!.directory.path, directory)) {
      return previous;
    }
    final entry = _Entry(
      hash,
      path.dirname(directory),
      previous?.usedAt ?? DateTime.now(),
      previous?.items ?? {},
      sharedDirectory: directory,
    );
    if (previous != null) {
      final metadata = cachedTorrentMetadata(
        previous.directory.path,
        hash: hash,
      );
      if (await metadata.exists()) {
        await cachedTorrentMetadata(
          directory,
          hash: hash,
          shared: true,
        ).writeAsBytes(await metadata.readAsBytes());
      }
      entries.remove(previous);
      if (!previous.shared &&
          !path.equals(previous.directory.path, directory)) {
        await _delete(previous.directory);
      }
    }
    entries.insert(0, entry);
    return entry;
  }
}

extension SharedTorrentCache on TorrentCache {
  Future<String?> sharedDirectoryFor(String hash) => _serial(() async {
    for (final e in await _read()) {
      if (e.hash == hash.toLowerCase() &&
          e.shared &&
          await e.directory.exists()) {
        return e.directory.path;
      }
    }
    return null;
  });

  /// Reconcile promotions and native release; trim only after owners are gone.
  Future<void> reconcile(List<TorrentSnapshot> torrents) => _serial(() async {
    final entries = await _read();
    var changed = false;
    for (final torrent in torrents.where(
      (t) => t.storage == TorrentStorage.kept,
    )) {
      final journal = StreamFiles(() => torrent.savePath, torrent.infoHash);
      if ((await journal.paths()).isEmpty) continue;
      final previous = entries
          .where((e) => e.hash == torrent.infoHash)
          .firstOrNull;
      final entry = await _share(entries, torrent.infoHash, torrent.savePath);
      changed |= !identical(entry, previous);
    }
    changed = await _trim(entries) || changed;
    if (changed) {
      await _write(entries);
    } else if (!_changes.isClosed) {
      // Native progress changes disk usage without changing entries.
      _changes.add(++_revision);
    }
  });
}
