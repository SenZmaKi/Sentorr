part of 'planner.dart';

extension ReplaceStalledDownload on DownloadPlanner {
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
      final owner = 'probe:${item.id}';
      final engine = _ref.read(torrentEngineProvider);
      var held = false;
      try {
        final metadata = await _ref
            .read(torrentMetadataProvider)
            .fetch(candidate.release, CancelToken());
        await engine.add(
          TorrentSource.metadata(
            metadata,
            expectedInfoHash: hash,
            trackers: candidate.release.trackers,
          ),
          owner: owner,
          directory: _ref.read(torrentDirectoryProvider),
        );
        held = true;
        if (!await _delivers(engine, candidate, item, owner, probe)) {
          _log.info('${candidate.release.name} sends nothing either');
          continue;
        }
        if (!stalled()) return false;
        // Held until queued, so what the probe received is kept.
        return await _swap(entry, candidate, metadata);
      } on Object catch (error) {
        _log.info('Could not try ${candidate.release.name}: $error');
      } finally {
        if (held) {
          await engine
              .release(hash, owner)
              .catchError(
                (Object error) =>
                    _log.warning('Could not release $owner', error),
              );
        }
      }
    }
    return false;
  }

  /// Whether [candidate] sends any of [item]'s file within [probe].
  Future<bool> _delivers(
    TorrentEngine engine,
    TorrentCandidate candidate,
    PlaybackItem item,
    String owner,
    Duration probe,
  ) async {
    final release = candidate.release;
    final hash = release.infoHash.toLowerCase();
    final file = playableFile(
      await engine.metadata(hash, timeout: probe),
      item,
      pack: candidate.requiresFileSelection,
      seriesPack: release.isSeriesPack,
      episodeMapping: release.episodeMapping,
    );
    if (file == null) return false;
    final before = engine.torrent(hash)?.receivedBytes ?? 0;
    final received = engine.states
        .map((_) => engine.torrent(hash)?.receivedBytes ?? 0)
        .firstWhere((bytes) => bytes > before)
        .then((_) => true)
        .timeout(probe, onTimeout: () => false);
    received.ignore();
    await engine.want(hash, owner, {file.index});
    return received;
  }

  Future<bool> _swap(
    LibraryEntry entry,
    TorrentCandidate candidate,
    Uint8List metadata,
  ) async {
    final item = entry.item;
    final library = _ref.read(libraryProvider.notifier);
    final planning = _ref.read(planningProvider.notifier);
    final queue = _ref.read(downloadQueueProvider);
    if (_ref.read(planningProvider).contains(item.id)) return false;
    final old = _download(entry.downloadId);
    // A token of its own, so queueing does not restart a cancelled season.
    final cancel = CancelToken();
    planning.start(item.id);
    try {
      await library.removeEntries([entry], unfinished: true);
      // It finished or started playing meanwhile: it stays, and must not be
      // deleted later with nothing replacing it.
      if (library.entry(item.id) != null) {
        library.keep(item.id);
        return false;
      }
      try {
        await _enqueue(
          item,
          candidate,
          origin: entry.origin,
          reason: entry.reason,
          cancel: cancel,
          existingMetadata: metadata,
        );
      } on Object catch (error) {
        if (library.entry(item.id) != null) rethrow;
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
          cancel: cancel,
          existingMetadata: old?.job.torrentData,
          fileIndex: entry.fileIndex,
          // It had its room before; refusing now would lose the download.
          checkDisk: false,
        );
        return false;
      } finally {
        // Back where it stood, rather than behind everything queued since.
        final now = library.entry(item.id);
        final place = queue.items.indexWhere((d) => d.id == entry.downloadId);
        if (now != null && place >= 0) {
          await queue.reorder(now.downloadId, place);
        }
      }
      _log.info(
        'Replaced stalled ${entry.release.name} with '
        '${candidate.release.name} for $item',
      );
      return true;
    } finally {
      planning.end(item.id);
    }
  }
}
