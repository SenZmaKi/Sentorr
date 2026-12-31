part of 'budget.dart';

/// Reads the free space on a path's drive; null when it can't be read.
final freeSpaceProvider = Provider<Future<int?> Function(String path)>(
  (ref) => freeBytes,
);

/// Left free on the drive, for the system and everything else on it.
const _spareBytes = 500 * 1024 * 1024;

extension _DiskRoom on DownloadBudget {
  /// Makes sure [bytes] more of [item] fit the drive [root] is on, besides
  /// what is still to arrive of the downloads there. Deletes from [sizes]
  /// what the budget would to make room; throws [DownloadDiskFull] when that
  /// is not enough.
  Future<void> _fitDisk(
    PlaybackItem item,
    int bytes,
    LibraryOrigin origin,
    String root,
    List<_Space> sizes,
    CancelToken? cancel,
  ) async {
    final free = await _ref.read(freeSpaceProvider)(root);
    if (free == null) {
      _log.info('Could not read the free space at $root; not checking it');
      return;
    }
    final here = [
      for (final (entry, size) in sizes)
        if (entry == null || p.isWithin(root, entry.path)) (entry, size),
    ];
    final left = free - _spareBytes - _toArrive(here) + _replacedBytes(item);
    if (bytes <= left) return;
    _log.info(
      '$item needs $bytes bytes at $root, which has $free free and '
      '$left to give',
    );
    final freed = _choose(here, bytes - left, origin: origin);
    if (freed == null) throw DownloadDiskFull(needs: bytes, left: left);
    cancel?.throwIfCancellationRequested();
    await _delete(freed, 'make room on the drive for $item');
    // Gone from here on, so the budget does not count or pick them again.
    final library = _ref.read(libraryProvider.notifier);
    sizes.removeWhere((s) => s.$1 != null && library.entry(s.$1!.id) == null);
  }

  /// What [here] will still write: free space that is already spoken for.
  int _toArrive(List<_Space> here) {
    final downloads = {
      for (final d in _ref.read(downloadQueueProvider).items) d.id: d,
    };
    final copying = _ref.read(copyingProvider);
    var bytes = 0;
    for (final (entry, size) in here) {
      if (entry == null) {
        // Held for one being queued.
        bytes += size;
      } else if (copying[entry.id] case final copy?) {
        bytes += (size * (1 - copy.progress)).round();
      } else if (downloads[entry.downloadId] case final download?
          when !download.hasFinishedDownloading &&
              !download.status.isTerminal) {
        bytes += max(0, size - download.downloadedBytes);
      }
    }
    return bytes;
  }

  /// What [item]'s failed or unfinished download fetched, which its new one
  /// goes on from or replaces.
  int _replacedBytes(PlaybackItem item) {
    final entry = _ref.read(libraryProvider.notifier).entry(item.id);
    return _ref
            .read(downloadQueueProvider)
            .items
            .where(
              (d) =>
                  d.id == entry?.downloadId &&
                  (d.status == DownloadStatus.failed ||
                      (!d.hasFinishedDownloading && !d.status.isTerminal)),
            )
            .firstOrNull
            ?.downloadedBytes ??
        0;
  }
}
