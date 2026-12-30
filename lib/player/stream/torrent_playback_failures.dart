part of 'torrent_playback.dart';

extension _TorrentPlaybackFailures on TorrentPlayback {
  /// Starts a pending automatic switch without waiting.
  void _switchNow() {
    final s = status.value;
    if (s?.stage == StreamStage.switching) unawaited(_switch(s!.next!));
  }

  /// Stops a pending automatic switch so the viewer can choose.
  void _hold() {
    final s = status.value;
    if (s?.stage != StreamStage.switching) return;
    _switchTimer?.cancel();
    _dropBackup();
    status.value = s!.copyWith(stage: StreamStage.failed);
  }

  /// The player could not read the stream it was handed, e.g. a format it
  /// does not support: that torrent failed. False when nothing streams.
  bool _unplayable() {
    final s = status.value, item = _item;
    if (s == null ||
        item == null ||
        !(_local || _served != null) ||
        (s.stage != StreamStage.streaming &&
            s.stage != StreamStage.preparing)) {
      return false;
    }
    if (_peerFile != null) {
      unawaited(_recoverPeer());
      return true;
    }
    if (s.localFile case final path?) {
      _failLocal(path);
      return true;
    }
    _fail(_generation, item, s.torrent, const _Unplayable(), null);
    return true;
  }

  /// The downloaded file at [path] could not be played, whether it refused
  /// to open or failed later. Keeps the file's identity, which is what
  /// offers its recovery.
  void _failLocal(String path) => _stopLocal(
    path,
    hasMissingHeader(path)
        ? 'This file is incomplete or damaged. Verify and recover it '
              'to download the missing pieces.'
        : "This video couldn't be played. The file may be damaged "
              'or use an unsupported format.',
  );

  void _failMissing(int generation, String path) {
    if (_stale(generation)) return;
    _log.warning('Not streaming $_item: its download is missing at $path');
    _stopLocal(path, 'The downloaded file is missing.');
  }

  void _stopLocal(String path, String problem) {
    _generation++;
    unawaited(_release());
    status.value = StreamStatus(
      stage: StreamStage.failed,
      localFile: path,
      problem: problem,
    );
  }

  /// Marks [candidate] failed and queues the next untried torrent, unless
  /// none is left or the automatic switches are spent.
  void _fail(
    int generation,
    PlaybackItem item,
    TorrentCandidate? candidate,
    Object error,
    StackTrace? stack,
  ) {
    if (_stale(generation) || _cancelled(error)) return;
    _log.warning('Could not stream ${item.name}', error, stack);
    final s = status.value!;
    if (s.stage == StreamStage.streaming ||
        s.stage == StreamStage.reconnecting) {
      _start = resumePosition;
    }
    final failedGeneration = ++_generation;
    unawaited(_release());
    final failed = {
      ...s.failed,
      if (candidate != null) candidate.release.infoHash,
    };
    final stopped = StreamStatus(
      stage: StreamStage.failed,
      torrent: candidate ?? s.torrent,
      problem: _describe(error),
      options: s.options,
      failed: failed,
    );
    final engineFailed =
        error is TorrentStreamException &&
        (error.code == TorrentStreamErrorCode.workerExited ||
            engine.failure != null);
    // Every torrent saves to the same disk: another would fail the same way.
    final storageFailed = _storageFailure(error);
    if (storageFailed) {
      _log.warning('Not switching torrents for $item: storage failed: $error');
    }
    final next = candidate == null || engineFailed || storageFailed
        ? null
        // A backup already under way has a head start on the rest.
        : _backup?.candidate ??
              s.options?.candidates
                  .where((c) => !failed.contains(c.release.infoHash))
                  .firstOrNull;
    if (next == null || _autoSwitches >= TorrentPlayback.maxAutoSwitches) {
      _log.info(
        next == null
            ? 'No untried torrents left for $item'
            : 'Automatic switches spent; waiting for the viewer',
      );
      _dropBackup();
      status.value = stopped;
      return;
    }
    final delay = promptDelay();
    if (delay != null) _autoSwitches++;
    _log.info(
      delay == null
          ? 'Offering ${next.release.name}; countdowns are off, so it waits '
                'for the viewer'
          : 'Switching to ${next.release.name} in ${delay.inSeconds}s '
                '($_autoSwitches/${TorrentPlayback.maxAutoSwitches})',
    );
    _promptSwitch(failedGeneration, stopped, next, delay);
  }

  /// Shows [next] over [stopped] and starts it after [delay], or leaves that
  /// to the viewer when null.
  void _promptSwitch(
    int generation,
    StreamStatus stopped,
    TorrentCandidate next,
    Duration? delay,
  ) {
    status.value = stopped.switching(next, delay);
    if (delay == null) return;
    _switchTimer = Timer(delay, () {
      if (!_stale(generation)) unawaited(_switch(next));
    });
  }

  bool _cancelled(Object error) =>
      (error is DioException && CancelToken.isCancel(error)) ||
      (error is TorrentStreamException &&
          error.code == TorrentStreamErrorCode.cancelled);

  static bool _storageFailure(Object error) =>
      error is _StorageFailure ||
      (error is FileSystemException &&
          // ERROR_HANDLE_DISK_FULL / ERROR_DISK_FULL on Windows, else ENOSPC.
          (Platform.isWindows ? const {39, 112} : const {28}).contains(
            error.osError?.errorCode,
          ));

  String _describe(Object error) => switch (error) {
    _Problem(:final message) => message,
    _StorageFailure(:final reason) => "Couldn't save the video: $reason",
    FileSystemException() when _storageFailure(error) =>
      "Couldn't save the video: the disk is full.",
    _Unplayable() =>
      "This video couldn't be played. It may be in a format this device "
          'does not support.',
    TorrentStreamException(code: TorrentStreamErrorCode.workerExited) =>
      'The torrent engine stopped unexpectedly.',
    TorrentStreamException(code: TorrentStreamErrorCode.timeout) =>
      'No peers sent the video in time.',
    TorrentStreamException() => "The torrent couldn't be streamed.",
    _ => "Couldn't start this video. Check your connection.",
  };
}

String _mib(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';

class _Problem implements Exception {
  const _Problem(this.message);
  final String message;

  @override
  String toString() => message;
}

class _Unplayable implements Exception {
  const _Unplayable();

  @override
  String toString() => 'The player could not decode the stream';
}

/// The torrent's storage failed, e.g. a full disk.
class _StorageFailure implements Exception {
  const _StorageFailure(this.reason);
  final String reason;

  @override
  String toString() => "Couldn't save the video: $reason";
}
