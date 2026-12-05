part of 'queue.dart';

/// Each preparation has its own owner: releasing a stale attempt cannot
/// remove a resumed download's hold on the same torrent.
class _DownloadAttempt {
  _DownloadAttempt(this.owner);
  final String owner;
  String? hash;
  bool deleteFiles = false;

  /// The disk check in flight, which later ticks join instead of repeating.
  Future<void>? verification;
}

extension DownloadEngineOperations on DownloadQueue {
  Future<List<Future<void>>> _tick() async {
    final checks = <Future<void>>[];
    final failure = torrents.failure;
    if (failure != null) {
      var changed = false;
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
        _log.info(
          '${_name(previous)} stopped sharing: its files are missing or '
          'damaged on disk',
        );
        await _release(previous);
        _replace(_afterFailure(previous, 'Files missing on disk'));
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
          final attempt = _attempts[id]!;
          checks.add(
            attempt.verification ??= _verifyCompletion(
              next,
              attempt,
            ).whenComplete(() => attempt.verification = null),
          );
        } else {
          next = await _finish(next);
        }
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
      bytes = await torrents.verify(item.infoHash!);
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

  Future<void> _release(DownloadItem item, {bool deleteFiles = false}) async {
    _attached.remove(item.id);
    _running.remove(item.id);
    final attempt = _attempts.remove(item.id);
    if (attempt == null) return;
    await _releaseAttempt(attempt, deleteFiles: deleteFiles);
  }

  Future<void> _releaseAttempt(
    _DownloadAttempt attempt, {
    bool deleteFiles = false,
  }) async {
    attempt.deleteFiles |= deleteFiles;
    final hash = attempt.hash;
    if (hash == null) return;
    try {
      await torrents
          .release(hash, attempt.owner, deleteFiles: attempt.deleteFiles)
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      _log.warning('Could not release ${attempt.owner}', error);
    }
  }
}
