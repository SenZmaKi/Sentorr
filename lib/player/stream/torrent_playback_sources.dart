part of 'torrent_playback.dart';

/// Finds the torrents for an item that arrived without one, e.g. the next
/// episode in a queue, ranked best first.
typedef TorrentFinder = Future<TorrentResolution> Function(
  PlaybackItem item,
  CancelToken cancel,
);

/// The engine settings for a session streaming [release], read as each
/// session starts so changes apply to the next torrent.
typedef SessionConfig = Future<TorrentStreamConfig> Function(
  TorrentRelease release,
);

typedef MetadataFetcher = Future<Uint8List> Function(
  TorrentRelease release,
  CancelToken cancel,
);

/// Picks where a new play comes from: the viewer's download, a paired
/// device, a kept stream, or a torrent search.
extension _TorrentPlaybackSources on TorrentPlayback {
  Future<void> _playFrom(
    int generation,
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    PeerFile? source,
  }) async {
    OfflineSource? saved;
    if (source == null &&
        torrent == null &&
        options == null &&
        discover != null) {
      status.value = const StreamStatus(stage: StreamStage.finding);
      try {
        final found = await discover!(item, _cancel!);
        if (_stale(generation)) return;
        saved = found.source;
        options = found.torrents;
      } catch (error, stack) {
        if (!_stale(generation)) _fail(generation, item, null, error, stack);
        return;
      }
    } else {
      saved =
          source ?? (torrent == null && options == null ? offline(item) : null);
      if (source == null &&
          torrent == null &&
          options == null &&
          (saved == null || saved is PeerFile) &&
          peerLookup != null) {
        saved = await peerLookup!(item, _failedPeers);
        if (_stale(generation)) return;
      }
    }
    if (saved != null && await _playSaved(generation, item, saved, start)) {
      return;
    }
    await _playSearched(generation, item, torrent, options, start);
  }

  /// Plays [saved]; false when it is a finished file that has gone missing.
  Future<bool> _playSaved(
    int generation,
    PlaybackItem item,
    OfflineSource saved,
    Duration? start,
  ) async {
    switch (saved) {
      case LocalFile(:final path, :final transfers):
        if (!File(path).existsSync()) return false;
        try {
          await _playLocal(
            generation,
            item,
            Uri.file(path),
            start,
            transfers: transfers,
          );
        } catch (error, stack) {
          _fail(generation, item, null, error, stack);
        }
      case PeerFile():
        _peerFile = saved;
        try {
          await _playLocal(
            generation,
            item,
            saved.url,
            start,
            peer: saved.deviceName,
            buffered: saved.buffered,
          );
        } catch (error) {
          _log.info('Peer open failed: $error');
          if (!_stale(generation)) await _recoverPeer();
        }
      case CachedPlayback(:final torrent, :final fileIndex):
        await _streamSaved(generation, item, torrent, fileIndex, start);
      case DownloadTorrent(:final torrent, :final fileIndex):
        _log.info('Streaming $item from its download');
        await _streamSaved(generation, item, torrent, fileIndex, start);
    }
    return true;
  }

  Future<void> _streamSaved(
    int generation,
    PlaybackItem item,
    TorrentCandidate torrent,
    int? fileIndex,
    Duration? start,
  ) async {
    status.value = StreamStatus(
      stage: StreamStage.connecting,
      torrent: torrent,
    );
    try {
      await _stream(
        generation,
        item,
        torrent,
        resume: start,
        fileIndex: fileIndex,
      );
    } catch (error, stack) {
      _fail(generation, item, torrent, error, stack);
    }
  }

  Future<void> _playSearched(
    int generation,
    PlaybackItem item,
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
  ) async {
    status.value = StreamStatus(
      stage: torrent == null && options == null
          ? StreamStage.finding
          : StreamStage.connecting,
      torrent: torrent,
      options: options,
    );
    TorrentCandidate? candidate;
    try {
      final found =
          options ??
          (torrent == null && prepared?.candidateFor(item.id) == null
              ? await find(item, _cancel!)
              : null);
      if (_stale(generation)) return;
      candidate = torrent ?? prepared?.candidateFor(item.id) ?? found?.best;
      if (candidate == null) {
        throw const _Problem("Couldn't find a torrent for this.");
      }
      _update(generation, (s) => s.copyWith(options: found));
      // Picking something other than the best match is a deliberate choice.
      final best = found?.best?.release.infoHash;
      await _stream(
        generation,
        item,
        candidate,
        resume: start,
        race:
            torrent == null || best == null || best == torrent.release.infoHash,
      );
    } catch (error, stack) {
      // A torrent handed in without alternatives, e.g. one saved for
      // resuming, falls back to a search.
      if (torrent != null && options == null && !_stale(generation)) {
        try {
          final found = await find(item, _cancel!);
          _update(generation, (s) => s.copyWith(options: found));
        } on Object catch (searchError) {
          _log.info('Search for alternatives failed: $searchError');
        }
      }
      _fail(generation, item, candidate, error, stack);
    }
  }

  Future<void> _switch(
    TorrentCandidate candidate, {
    TorrentResolution? options,
    Duration? resume,
    bool race = true,
  }) async {
    _peerRecovery = null;
    _fallbackOrigin = null;
    final item = _item, previous = status.value;
    if (item == null) return;
    final generation = await _begin();
    if (generation == null) return;
    _peerFile = null;
    _pinnedSource = false;
    _start = resume ?? _start;
    status.value = StreamStatus(
      stage: StreamStage.connecting,
      torrent: candidate,
      options: options ?? previous?.options,
      // A new list is a new search: nothing in it has failed yet.
      failed: options == null ? previous?.failed ?? const {} : const {},
    );
    try {
      await _stream(
        generation,
        item,
        candidate,
        resume: resume ?? _start,
        race: race,
      );
    } catch (error, stack) {
      _fail(generation, item, candidate, error, stack);
    }
  }

  Future<void> _switchByViewer(
    TorrentCandidate candidate,
    TorrentResolution? options,
  ) {
    final s = status.value;
    final position = _player.state.position;
    _log.info(
      'Viewer switched ${_item ?? 'item'} to ${candidate.release.name}',
    );
    _autoSwitches = 0;
    return _switch(
      candidate,
      options: options,
      race: false,
      resume: s?.stage == StreamStage.streaming && position > Duration.zero
          ? position
          : null,
    );
  }
}
