part of 'queue.dart';

/// Letting torrents go, reporting releases the engine refused or took too
/// long for, so their files are not deleted while still open.
extension DownloadReleases on DownloadQueue {
  /// Lets [item]'s torrent go. Internal callers carry on whatever happens;
  /// [cancel] reports a failed or timed-out release through [_releases],
  /// and keeps the attempt in [_unreleased] so a later cancel retries it.
  Future<void> _release(DownloadItem item, {bool deleteFiles = false}) {
    _attached.remove(item.id);
    _running.remove(item.id);
    _uploadBefore.remove(item.id);
    _progressed.remove(item.id);
    final attempt = _attempts.remove(item.id);
    if (attempt == null) return Future.value();
    return _track(
      item.id,
      attempt,
      _releaseAttempt(attempt, deleteFiles: deleteFiles),
    );
  }

  /// Releases [id]'s attempt whose earlier release failed, if one did.
  Future<void> _retryRelease(String id) {
    final attempt = _unreleased.remove(id);
    if (attempt == null) return Future.value();
    _log.info('Retrying the release of ${attempt.owner}');
    return _track(id, attempt, _releaseAttempt(attempt));
  }

  Future<void> _track(
    String id,
    _DownloadAttempt attempt,
    Future<void> release,
  ) {
    _releases[id] = release;
    release
        .then(
          (_) {
            if (identical(_releases[id], release)) _releases.remove(id);
          },
          onError: (Object _) {
            if (!identical(_releases[id], release)) return;
            _releases.remove(id);
            _unreleased[id] = attempt;
          },
        )
        .ignore();
    return release.catchError((Object _) {});
  }

  /// Lets [attempt]'s torrent go; one still being added is let go by its
  /// preparation once the add returns, which this waits for. Throws
  /// [TorrentReleaseFailed] when the engine does not let go in time.
  Future<void> _releaseAttempt(
    _DownloadAttempt attempt, {
    bool deleteFiles = false,
  }) async {
    attempt.deleteFiles |= deleteFiles;
    if (attempt.hash == null) {
      if (!attempt.adding) return;
      try {
        await attempt.settled.future.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        _log.warning('${attempt.owner} is still being added; not released');
        throw TorrentReleaseFailed(attempt.owner, 'still being added');
      }
      return;
    }
    await _releaseHeld(attempt);
  }

  Future<void> _releaseHeld(_DownloadAttempt attempt) async {
    final hash = attempt.hash;
    if (hash == null || attempt.released) return;
    try {
      await torrents
          .release(hash, attempt.owner, deleteFiles: attempt.deleteFiles)
          .timeout(const Duration(seconds: 5));
      attempt.released = true;
    } catch (error) {
      _log.warning('Could not release ${attempt.owner}', error);
      throw TorrentReleaseFailed(attempt.owner, '$error');
    }
  }
}
