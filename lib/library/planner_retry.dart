part of 'planner.dart';

/// The failed download could not make way, so no other torrent can either.
class _FailedKept extends DownloadPlanException {
  const _FailedKept(super.message);
}

/// Replacing a failed download. What it left on disk goes only once another
/// torrent is ready to take its place, and not at all when the pick is the
/// torrent that failed.
extension _RetryDownload on DownloadPlanner {
  /// Goes on with [item]'s failed download when [candidate] is its own
  /// torrent, now for [origin]; false when it has to be queued anew.
  Future<bool> _resumeFailed(
    PlaybackItem item,
    TorrentCandidate candidate,
    LibraryOrigin origin,
  ) async {
    final library = _ref.read(libraryProvider.notifier);
    final known = library.entry(item.id);
    if (known == null ||
        known.infoHash.toLowerCase() !=
            candidate.release.infoHash.toLowerCase() ||
        !await library.retry(item.id)) {
      return false;
    }
    _log.info('Resuming the failed download of $item; its data stays');
    if (origin == LibraryOrigin.manual && known.automatic) {
      await library.update(known.owned(LibraryOrigin.manual));
      await _ref.read(downloadQueueProvider).promote(known.downloadId);
    }
    return true;
  }

  /// Deletes what [item]'s failed download left, right before a download of
  /// [release]'s file [fileIndex] to [path] takes its place. The same file
  /// of the same torrent stays, to go on from. Throws when it can't be
  /// deleted, or is no longer a failure.
  Future<void> _dropFailed(
    PlaybackItem item,
    TorrentRelease release,
    int fileIndex,
    String path,
  ) async {
    final library = _ref.read(libraryProvider.notifier);
    final known = library.entry(item.id);
    if (known == null) return;
    if (library.stateOf(known) is! DownloadFailed) {
      throw const _FailedKept('It is already downloading.');
    }
    if (known.infoHash.toLowerCase() == release.infoHash.toLowerCase() &&
        known.fileIndex == fileIndex &&
        p.equals(known.path, path)) {
      return;
    }
    await library.removeEntries([known], unfinished: true);
    if (library.entry(item.id) != null) {
      // Nothing replaces it now, so it is not left waiting to be deleted.
      library.keep(item.id);
      throw const _FailedKept(
        'Its earlier file is still being read. Try again once that stops.',
      );
    }
  }
}
