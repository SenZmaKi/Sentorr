part of 'queue.dart';

/// Which downloads and shares run: slots, holds and playback.
extension DownloadSlots on DownloadQueue {
  /// Seeds when settings ask, then completes and lets the torrent go.
  Future<DownloadItem> _finish(DownloadItem item) async {
    final started = item.seedingStartedAt ?? DateTime.now();
    final done = seedingDone(item, settings, started);
    if (!done) {
      return item.copyWith(
        status: item.seedingStartedAt == null
            ? DownloadStatus.seeding
            : item.status,
        seedingStartedAt: started,
      );
    }
    await _release(item);
    return item
        .copyWith(seedingStartedAt: started)
        .withStatus(DownloadStatus.completed);
  }

  /// Gives queue slots in order, the viewer's downloads before background
  /// ones; a download being watched always runs, and while an active
  /// stream needs more bytes the others can wait. Background downloads
  /// also wait while held or while any of the viewer's are unfinished.
  void _reconcile() {
    final watched = {
      for (final t in torrents.torrents)
        if (t.streams.any(
          (s) =>
              !t.pausedOwners.contains(s.owner) &&
              t.bytesOf(s.file.index) < s.file.length,
        ))
          t.infoHash,
    };
    final yieldToPlayback = settings.pauseWhileStreaming && watched.isNotEmpty;
    var downloads = settings.maxActiveDownloads;
    var seeds = settings.maxActiveSeeds;
    var background = DownloadQueue.maxActiveBackground;
    final foregroundPending = _items.any(
      (i) =>
          !i.job.background &&
          !i.status.isTerminal &&
          i.status != DownloadStatus.paused &&
          !i.hasFinishedDownloading,
    );
    final backgroundWaits = _backgroundHold != null || foregroundPending;
    final ordered = [
      ..._items.where((i) => !i.job.background),
      ..._items.where((i) => i.job.background),
    ];
    for (final item in ordered) {
      if (!_attached.contains(item.id) ||
          item.status.isTerminal ||
          item.status == DownloadStatus.paused) {
        if (_attached.contains(item.id)) _hold(item, running: false);
        continue;
      }
      final isSeed = item.seedingStartedAt != null;
      final isWatched = watched.contains(item.infoHash);
      final waits =
          item.job.background &&
          (_backgroundHold != null ||
              (!isSeed && (backgroundWaits || background-- <= 0)));
      var allowed = !waits && (isSeed ? seeds-- > 0 : downloads-- > 0);
      if (yieldToPlayback && !isWatched) allowed = false;
      if (isWatched) allowed = true;
      _hold(item, running: allowed);
      final status = !allowed
          ? DownloadStatus.queued
          : isSeed
          ? DownloadStatus.seeding
          : DownloadStatus.downloading;
      if (item.status != status) _replace(item.withStatus(status));
    }
  }
}
