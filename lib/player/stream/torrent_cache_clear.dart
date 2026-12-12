part of 'torrent_cache.dart';

/// Measuring and clearing everything kept, leaving live sessions' folders.
extension TorrentCacheClearing on TorrentCache {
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
          _pins.containsKey(TorrentCache._key(e.directory)) ||
          !await _deleteEntry(e)) {
        _pendingShared.add(_sharedKey(e));
        deferred.add(e);
      }
    }
    final skip = {
      for (final e in deferred)
        if (!e.shared) TorrentCache._key(e.directory),
    };
    final folders = [
      for (final d in await _folders(roots))
        if (!skip.contains(TorrentCache._key(d)) &&
            !(inUse?.call(d.path) ?? false))
          d,
    ];
    _log.info(
      'Clearing ${folders.length} kept torrent folders'
      '${deferred.isEmpty ? '' : '; ${deferred.length} in use wait'}',
    );
    final failed = <String>{};
    for (final d in folders) {
      if (!await _delete(d)) failed.add(TorrentCache._key(d));
    }
    // Keep what could not be removed counted, for the next trim to retry.
    for (final e in entries) {
      if (!e.shared && failed.contains(TorrentCache._key(e.directory))) {
        _pendingShared.add(_sharedKey(e));
        deferred.add(e);
      }
    }
    await _write(deferred);
  });
}
