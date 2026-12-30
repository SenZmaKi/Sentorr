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

  /// Ends sharing [id]'s torrent; its finished file stays.
  Future<void> stopSharing(String id) => _serial(() async {
    final item = _item(id);
    if (!item.hasFinishedDownloading || item.status.isTerminal) return;
    _log.info('Stopped sharing ${_name(item)}');
    await _release(item);
    _replace(item.withStatus(DownloadStatus.completed));
    _reconcile();
    await _commit();
  });

  /// Whether [item] is running but has received nothing for [stallAfter].
  bool _stalled(DownloadItem item) {
    if (item.status != DownloadStatus.downloading ||
        item.seedingStartedAt != null ||
        item.isDone) {
      return false;
    }
    final last = _progressed[item.id];
    return last != null && now().difference(last) >= DownloadQueue.stallAfter;
  }

  /// Gives queue slots in order, the viewer's downloads before background
  /// ones; a download being watched always runs, and while an active
  /// stream needs more bytes the others can wait. Background downloads
  /// also wait while held or while any of the viewer's are unfinished. A
  /// stalled one keeps trying without its slot, so a torrent nobody shares
  /// can't hold up the rest.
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
    // As many stalled ones may run besides, so they can't pile up forever.
    var stalls = settings.maxActiveDownloads;
    var seeds = settings.maxActiveSeeds;
    var background = DownloadQueue.maxActiveBackground;
    final foregroundPending = _items.any(
      (i) =>
          !i.job.background &&
          !i.status.isTerminal &&
          i.status != DownloadStatus.paused &&
          !i.hasFinishedDownloading &&
          !_stalled(i),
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
      final stalled = _stalled(item);
      final waits =
          item.job.background &&
          (_backgroundHold != null ||
              (!isSeed && (backgroundWaits || background-- <= 0)));
      var allowed =
          !waits &&
          (isSeed ? seeds-- > 0 : (stalled && stalls-- > 0) || downloads-- > 0);
      if (yieldToPlayback && !isWatched) allowed = false;
      if (isWatched) allowed = true;
      _hold(item, running: allowed);
      final status = !allowed
          ? DownloadStatus.queued
          : isSeed
          ? DownloadStatus.seeding
          : DownloadStatus.downloading;
      final detail = !allowed
          ? _waitOf(
              item,
              yielding: yieldToPlayback,
              foregroundPending: foregroundPending,
            )
          : !isSeed && item.isDone && _attempts[item.id]?.verification != null
          ? DownloadDetail.verifying
          : stalled
          ? DownloadDetail.stalled
          : null;
      if (stalled && item.detail != DownloadDetail.stalled) {
        _log.info(
          '${_name(item)} received nothing for '
          '${DownloadQueue.stallAfter.inMinutes} minutes; '
          'others may use its slot',
        );
      }
      if (item.status != status || item.detail != detail) {
        _replace(item.withStatus(status).copyWith(detail: detail));
      }
    }
  }

  /// Why [item] is not running.
  DownloadDetail _waitOf(
    DownloadItem item, {
    required bool yielding,
    required bool foregroundPending,
  }) {
    if (yielding) return DownloadDetail.waitsForPlayback;
    if (item.job.background) {
      switch (_backgroundHold) {
        case null:
          break;
        case 'offline':
          return DownloadDetail.waitsForInternet;
        case 'mobileData':
          return DownloadDetail.waitsForWifi;
        default:
          return DownloadDetail.waitsForPlayback;
      }
      if (foregroundPending && item.seedingStartedAt == null) {
        return DownloadDetail.waitsForDownloads;
      }
    }
    return DownloadDetail.waitsForSlot;
  }
}
