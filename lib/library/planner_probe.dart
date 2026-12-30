part of 'planner.dart';

/// Trying a torrent out before anything makes way for it.
extension _ProbeTorrent on DownloadPlanner {
  /// Runs [then] with [candidate]'s metadata once it is seen to send
  /// [item]'s file within [probe], holding its torrent as [owner]
  /// meanwhile, so what arrived is kept. Null when it sends nothing.
  Future<T?> _trying<T extends Object>(
    TorrentCandidate candidate,
    PlaybackItem item, {
    required String owner,
    required Duration probe,
    required Future<T> Function(Uint8List metadata) then,
    CancelToken? cancel,
  }) async {
    final engine = _ref.read(torrentEngineProvider);
    final release = candidate.release;
    final hash = release.infoHash.toLowerCase();
    final metadata = await _ref
        .read(torrentMetadataProvider)
        .fetch(release, cancel ?? CancelToken());
    cancel?.throwIfCancellationRequested();
    await engine.add(
      TorrentSource.metadata(
        metadata,
        expectedInfoHash: hash,
        trackers: release.trackers,
      ),
      owner: owner,
      directory: _ref.read(torrentDirectoryProvider),
    );
    try {
      final delivers = await whilePlanning(
        _delivers(engine, candidate, item, owner, probe),
        cancel,
      );
      return delivers ? await then(metadata) : null;
    } finally {
      // An engine slow to let go must not hold up what follows.
      await engine
          .release(hash, owner)
          .timeout(const Duration(seconds: 35))
          .catchError(
            (Object error) => _log.warning('Could not release $owner', error),
          );
    }
  }

  /// Whether [candidate] sends any of [item]'s file within [probe], or all
  /// of it is here already.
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
    if (file == null) throw DownloadPlanException(_lacks(item));
    final before = engine.torrent(hash)?.receivedBytes ?? 0;
    bool arrived() {
      final torrent = engine.torrent(hash);
      return torrent != null &&
          (torrent.receivedBytes > before ||
              torrent.bytesOf(file.index) >= file.length);
    }

    final received = engine.states
        .map((_) => arrived())
        .firstWhere((arrived) => arrived)
        .timeout(probe, onTimeout: () => false);
    received.ignore();
    final wanting = engine
        .want(hash, owner, {file.index})
        .then((_) => true)
        .timeout(probe, onTimeout: () => false);
    if (!await wanting) {
      _log.warning('The engine did not start ${release.name} in time');
      return false;
    }
    return arrived() || await received;
  }
}

String _lacks(PlaybackItem item) => item.isEpisode
    ? "This torrent doesn't contain the episode."
    : "This torrent doesn't contain a playable video.";
