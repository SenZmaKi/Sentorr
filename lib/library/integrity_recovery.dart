part of 'integrity.dart';

/// Recovery, apart from checking: replaces [LibraryIntegrity.recover]'s
/// download with one that keeps the valid bytes.
extension _IntegrityRecovery on LibraryIntegrity {
  Future<void> _recover(LibraryEntry entry) async {
    final data = await metadata(entry);
    if (data == null) {
      throw StateError('Connect to the internet to recover this file.');
    }
    // Replacing the download while a check hashes its files would race.
    await _tail;
    // Removed or replaced while waiting: recovering would bring it back.
    final library = ref.read(libraryProvider.notifier);
    if (ref.read(torrentGuardProvider).deleting(entry.infoHash) ||
        !entry.sameFile(library.entry(entry.id))) {
      throw StateError('${entry.id} changed before its recovery started');
    }
    _log.info('Recovering ${entry.id} (${entry.infoHash})');
    final queue = ref.read(downloadQueueProvider);
    if (queue.items.any((d) => d.id == entry.downloadId)) {
      await queue.cancel(entry.downloadId);
    }
    final id = await queue.enqueue(
      TorrentDownloadJob(
        title: entry.item.label,
        torrentData: data,
        trackers: entry.release.trackers,
        destinationDirectory: entry.saveDirectory,
        selectedFileIndices: [entry.fileIndex],
        renamedFiles: {entry.fileIndex: entry.savedName},
      ),
    );
    await library.add(
      LibraryEntry(
        item: entry.item,
        downloadId: id,
        release: entry.release,
        fileIndex: entry.fileIndex,
        path: entry.path,
        addedAt: entry.addedAt,
        origin: entry.origin,
        reason: entry.reason,
        bytes: entry.bytes,
        subtitles: entry.subtitles,
      ),
    );
  }
}
