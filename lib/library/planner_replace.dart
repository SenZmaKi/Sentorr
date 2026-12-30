part of 'planner.dart';

extension ReplaceDownload on DownloadPlanner {
  /// Swaps [entry]'s torrent, which sends nothing, for the best other one in
  /// the same quality, once that one is seen to send data. Tried torrents
  /// join [tried], up to [limit] in all. False leaves the download as it
  /// was, also when it is no longer [stalled] by then.
  Future<bool> replaceStalled(
    LibraryEntry entry, {
    required Set<String> tried,
    required bool Function() stalled,
    int limit = DownloadPlanner.maxFallbacks,
    Duration probe = const Duration(seconds: 60),
  }) async {
    final item = entry.item;
    tried.add(entry.infoHash.toLowerCase());
    final options = await _ref.read(torrentSearchProvider)(item);
    final automatic = entry.origin != LibraryOrigin.manual;
    final preferences = torrentPreferencesFor(
      _ref.read(settingsProvider).torrents,
    );
    // Kept for good, unlike a stream: another quality is not a substitute.
    final others = options.candidates.where(
      (c) =>
          !tried.contains(c.release.infoHash.toLowerCase()) &&
          c.release.resolution == entry.release.resolution &&
          (!automatic || TorrentMatch.forCandidate(c, preferences).exact),
    );
    for (final candidate in others.take(limit + 1 - tried.length).toList()) {
      if (!stalled()) return false;
      final hash = candidate.release.infoHash.toLowerCase();
      tried.add(hash);
      try {
        final swapped = await _trying(
          candidate,
          item,
          owner: 'probe:${item.id}',
          probe: probe,
          then: (metadata) async {
            if (!stalled()) return false;
            try {
              await _swap(entry, candidate, metadata, still: stalled);
              return true;
            } on Object catch (error) {
              _log.info('Left $item on ${entry.release.name}: $error');
              return false;
            }
          },
        );
        if (swapped != null) return swapped;
        _log.info('${candidate.release.name} sends nothing either');
      } on Object catch (error) {
        _log.info('Could not try ${candidate.release.name}: $error');
      }
    }
    return false;
  }

  /// Moves [entry]'s download to [candidate], the viewer's pick, at any
  /// progress and quality, once that is seen to send data. Its own torrent
  /// carries on until then; [onCommit] tells when it is about to go, after
  /// which [cancel] no longer stops the change. Throws, leaving the download
  /// as it was, when the pick sends nothing or can't be downloaded.
  Future<void> changeTorrent(
    LibraryEntry entry,
    TorrentCandidate candidate, {
    required CancelToken cancel,
    void Function()? onCommit,
    Duration probe = const Duration(seconds: 60),
  }) async {
    final item = entry.item;
    _log.info(
      'Changing $item from ${entry.release.name} to ${candidate.release.name}',
    );
    if (whyNotReplaceable(entry) case final reason?) {
      throw DownloadPlanException(reason);
    }
    final done = await _trying(
      candidate,
      item,
      owner: 'switch:${item.id}',
      probe: probe,
      cancel: cancel,
      then: (metadata) async {
        await _swap(
          entry,
          candidate,
          metadata,
          cancel: cancel,
          onCommit: onCommit,
        );
        return true;
      },
    );
    if (done == null) {
      throw const DownloadPlanException(
        'That torrent sent nothing. Your download stays on the one it had.',
      );
    }
  }

  /// Why [entry]'s torrent can't be changed now, in the viewer's terms;
  /// null when it can. [planned] when its replacement is what is planned.
  String? whyNotReplaceable(LibraryEntry entry, {bool planned = false}) {
    final library = _ref.read(libraryProvider.notifier);
    if (!entry.sameFile(library.entry(entry.id)) ||
        _ref.read(pendingRemovalsProvider).containsKey(entry.id)) {
      return 'This download was removed or replaced meanwhile.';
    }
    if (_ref.read(copyingProvider).containsKey(entry.id)) {
      return 'It is being copied from another device.';
    }
    if (!planned && _ref.read(planningProvider).contains(entry.id)) {
      return 'It is already being moved to another torrent.';
    }
    if (library.stateOf(entry) is Downloaded) {
      return 'It has already finished downloading.';
    }
    if (_ref.read(servedFilesProvider).serving(entry.path)) {
      return 'A paired device is streaming it. Stop it there first.';
    }
    if (fileInUse(_ref, entry) != null) {
      return 'It is being streamed. Stop watching it first.';
    }
    return null;
  }

  /// Queues [entry]'s item from [candidate] in its place, paused if it was.
  /// Everything that can refuse it is asked before the old download goes;
  /// nothing is left to be deleted later when it can't go now.
  Future<void> _swap(
    LibraryEntry entry,
    TorrentCandidate candidate,
    Uint8List metadata, {
    bool Function()? still,
    CancelToken? cancel,
    void Function()? onCommit,
  }) async {
    final item = entry.item;
    final library = _ref.read(libraryProvider.notifier);
    final planning = _ref.read(planningProvider.notifier);
    final queue = _ref.read(downloadQueueProvider);
    if (whyNotReplaceable(entry) case final reason?) {
      throw DownloadPlanException(reason);
    }
    final old = _download(entry.downloadId);
    // A token of its own, so queueing does not restart a cancelled season,
    // and cancelling has no effect once the old download is going.
    final queueing = CancelToken();
    var committed = false, paused = false;
    unawaited(
      cancel?.whenCancel.then((error) {
        if (!committed) queueing.cancel(error.error);
      }),
    );
    planning.start(item.id);
    try {
      try {
        await _enqueue(
          item,
          candidate,
          origin: entry.origin,
          reason: entry.reason,
          cancel: queueing,
          existingMetadata: metadata,
          paused: () => paused,
          makeWay: () async {
            // The queue would refuse it, after the old one was gone.
            final reason = _batchCancelled(item)
                ? 'Its season was cancelled meanwhile.'
                : whyNotReplaceable(entry, planned: true);
            if (reason != null || !(still?.call() ?? true)) {
              throw DownloadPlanException(reason ?? 'It is downloading again.');
            }
            committed = true;
            onCommit?.call();
            paused = switch (library.stateOf(entry)) {
              Downloading(status: OfflineProgress.paused) => true,
              _ => false,
            };
            await library.removeEntries([entry], unfinished: true);
            // It finished or started playing as it went: it stays, and must
            // not be deleted later with nothing replacing it.
            if (library.entry(item.id) != null) {
              library.keep(item.id);
              throw const DownloadPlanException(
                'It finished or started playing meanwhile, so it stays.',
              );
            }
          },
        );
      } on Object catch (error) {
        if (library.entry(item.id) != null || _batchCancelled(item)) rethrow;
        if (!committed) rethrow;
        _log.warning('Could not replace $item; restoring its torrent', error);
        await _enqueue(
          item,
          TorrentCandidate(
            release: entry.release,
            score: 0,
            qualityScore: 0,
            availabilityScore: 0,
            sizeScore: 0,
            requiresFileSelection: entry.release.isPack,
          ),
          origin: entry.origin,
          reason: entry.reason,
          cancel: CancelToken(),
          existingMetadata: old?.job.torrentData,
          fileIndex: entry.fileIndex,
          paused: () => paused,
          // It had its room before; refusing now would lose the download.
          checkDisk: false,
        );
        rethrow;
      } finally {
        // Back where it stood, rather than behind everything queued since.
        final now = library.entry(item.id);
        final place = queue.items.indexWhere((d) => d.id == entry.downloadId);
        if (now != null && now.downloadId != entry.downloadId && place >= 0) {
          await queue.reorder(now.downloadId, place);
        }
      }
      _log.info(
        'Replaced ${entry.release.name} with ${candidate.release.name} '
        'for $item',
      );
    } finally {
      planning.end(item.id);
    }
  }
}
