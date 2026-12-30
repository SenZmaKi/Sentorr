part of 'queue.dart';

/// Each preparation has its own owner: releasing a stale attempt cannot
/// remove a resumed download's hold on the same torrent.
class _DownloadAttempt {
  _DownloadAttempt(this.owner);
  final String owner;
  String? hash;
  bool deleteFiles = false;

  /// The disk check in flight; later ticks leave it be instead of repeating.
  Future<void>? verification;

  /// Whether the engine add is still in flight, its hash unknown.
  bool adding = false;

  /// Completes once preparation has let go of anything it added.
  final settled = Completer<void>();

  /// Set once the engine let go of this owner, so a retry does not repeat it.
  bool released = false;
}

extension DownloadEngineOperations on DownloadQueue {
  Future<List<Future<void>>> _tick() async {
    final checks = <Future<void>>[];
    final failure = torrents.failure;
    if (failure != null) {
      var changed = false;
      if (_items.any(
        (i) => !i.status.isTerminal && i.status != DownloadStatus.paused,
      )) {
        _log.warning('Torrent engine failed; stopping downloads: $failure');
      }
      for (final item in _items.toList()) {
        if (item.status.isTerminal || item.status == DownloadStatus.paused) {
          continue;
        }
        await _release(item);
        _replace(_afterFailure(item, failure));
        changed = true;
      }
      if (changed) {
        await _commit();
      } else {
        _publish();
      }
      return checks;
    }
    var changed = false;
    final snapshots = {for (final t in torrents.torrents) t.infoHash: t};
    for (final id in _attached.toList()) {
      final previous = _item(id);
      final torrent = snapshots[previous.infoHash];
      if (torrent == null) continue;
      if (torrent.error case final error?) {
        _log.warning('${_name(previous)} failed: $error');
        await _release(previous);
        _replace(_afterFailure(previous, error));
        changed = true;
        continue;
      }
      if (refetchingShared(previous, torrent)) {
        _log.warning(
          '${_name(previous)} stopped sharing: its files are missing or '
          'damaged on disk',
        );
        await _release(previous);
        _replace(_lostShare(previous, torrent));
        changed = true;
        continue;
      }
      var next = progressOf(
        previous,
        torrent,
        uploadedBefore: _uploadBefore[id] ?? 0,
      );
      if (next.isDone && previous.status != DownloadStatus.paused) {
        if (next.seedingStartedAt == null) {
          // Only the tick that starts a disk check waits for it.
          final attempt = _attempts[id]!;
          if (attempt.verification == null) {
            final check = _verifyCompletion(next, attempt);
            attempt.verification = check;
            checks.add(check.whenComplete(() => attempt.verification = null));
          }
        } else {
          next = await _finish(next);
        }
      }
      if (!_progressed.containsKey(id) ||
          previous.status != DownloadStatus.downloading ||
          next.downloadedBytes != previous.downloadedBytes ||
          next.downloadBytesPerSecond > 0) {
        _progressed[id] = now();
      }
      changed |= next.status != previous.status;
      if (next.status != previous.status) {
        _log.info(
          '${_name(next)}: ${previous.status.name} → ${next.status.name}',
        );
      }
      _replace(next);
    }
    _reconcile();
    if (changed) {
      await _commit();
    } else {
      _publish();
    }
    return checks;
  }

  /// Disk checks can take minutes. Wait outside the command queue so pause,
  /// cancel and other downloads remain responsive, then apply to this owner
  /// only: a cancelled or replaced attempt must never be completed later.
  Future<void> _verifyCompletion(
    DownloadItem item,
    _DownloadAttempt attempt,
  ) async {
    List<int>? bytes;
    Object? failure;
    try {
      final hash = item.infoHash!;
      // One check hashes the whole torrent: a season pack's episodes share it.
      bytes = await (_hashChecks[hash] ??= torrents.verify(hash).whenComplete(
        () {
          _hashChecks.remove(hash);
        },
      ));
    } catch (error, stack) {
      _log.warning('Download verification failed', error, stack);
      failure = error;
    }
    if (_disposed) return;
    await _serial(() async {
      if (!identical(_attempts[item.id], attempt) ||
          !_attached.contains(item.id)) {
        return;
      }
      final current = _item(item.id);
      if (failure != null) {
        await _release(current);
        _replace(
          current.withStatus(
            DownloadStatus.failed,
            error: 'Could not verify downloaded data: $failure',
          ),
        );
      } else {
        var next = current.copyWith(
          files: [
            for (final f in current.files)
              DownloadFileProgress(
                f.index,
                f.path,
                f.totalBytes,
                f.index < bytes!.length ? bytes[f.index] : 0,
              ),
          ],
        );
        if (next.isDone && next.status != DownloadStatus.paused) {
          next = await _finish(next);
        } else if (!next.isDone) {
          _log.warning(
            '${_name(next)} failed its disk check; downloading '
            '${next.totalBytes - next.downloadedBytes} missing bytes again',
          );
        }
        _replace(next);
      }
      _reconcile();
      await _commit();
    });
  }

  // Starting sharing records that all selected files finished downloading.
  // An engine failure ends sharing, without invalidating that completion.
  DownloadItem _afterFailure(DownloadItem item, String error) {
    if (item.seedingStartedAt != null) {
      return item
          .copyWith(
            files: [
              for (final f in item.files)
                DownloadFileProgress(
                  f.index,
                  f.path,
                  f.totalBytes,
                  f.totalBytes,
                ),
            ],
          )
          .withStatus(DownloadStatus.completed);
    }
    return item.withStatus(DownloadStatus.failed, error: error);
  }

  /// [item] after sharing found its files gone: failed with the bytes the
  /// check found, so retrying downloads the rest rather than sharing again.
  DownloadItem _lostShare(DownloadItem item, TorrentSnapshot torrent) =>
      DownloadItem(
        id: item.id,
        job: item.job,
        status: DownloadStatus.failed,
        infoHash: item.infoHash,
        uploadedBytes: item.uploadedBytes,
        error: 'Downloaded files are missing or damaged on disk',
        files: [
          for (final f in item.files)
            DownloadFileProgress(
              f.index,
              f.path,
              f.totalBytes,
              torrent.bytesOf(f.index).clamp(0, f.totalBytes),
            ),
        ],
      );

  void _hold(DownloadItem item, {required bool running}) {
    final hash = item.infoHash;
    final attempt = _attempts[item.id];
    if (_disposed ||
        hash == null ||
        attempt == null ||
        _running[item.id] == running) {
      return;
    }
    _running[item.id] = running;
    torrents.setPaused(hash, attempt.owner, !running).catchError((Object e) {
      if (identical(_attempts[item.id], attempt) &&
          _running[item.id] == running) {
        _running.remove(item.id);
      }
      _log.warning(
        'Could not ${running ? 'start' : 'pause'} ${_name(item)}',
        e,
      );
    });
  }
}
