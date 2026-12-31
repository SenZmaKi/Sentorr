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

/// What the viewer would object to in a torrent, in their terms; null when
/// it is what they asked for.
typedef Compromise = String? Function(TorrentCandidate torrent);

/// Picks where a new play comes from: the viewer's download, a paired
/// device, a kept stream, or a torrent search.
extension _TorrentPlaybackSources on TorrentPlayback {
  Future<void> _playFrom(
    int generation,
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    OfflineSource? source,
    bool remembered = false,
  }) async {
    OfflineSource? saved;
    final look =
        source == null && options == null && (torrent == null || remembered);
    if (look && discover != null) {
      status.value = const StreamStatus(stage: StreamStage.finding);
      try {
        final found = await discover!(item, _cancel!, search: torrent == null);
        if (_stale(generation)) return;
        saved = found.source;
        options = found.torrents;
      } catch (error, stack) {
        if (!_stale(generation)) _fail(generation, item, null, error, stack);
        return;
      }
    } else {
      saved = source ?? (look ? offline(item) : null);
      if (look && (saved == null || saved is PeerFile) && peerLookup != null) {
        saved = await peerLookup!(item, _failedPeers);
        if (_stale(generation)) return;
      }
    }
    if (saved != null) {
      if (torrent != null) {
        _log.info('$item has a copy now; not reopening its torrent');
      }
      return _playSaved(generation, item, saved, start);
    }
    await _playSearched(generation, item, torrent, options, start);
  }

  Future<void> _playSaved(
    int generation,
    PlaybackItem item,
    OfflineSource saved,
    Duration? start,
  ) async {
    switch (saved) {
      case LocalFile(:final path, :final transfers, :final fileKey):
        if (!File(path).existsSync()) return _failMissing(generation, path);
        try {
          await _playLocal(
            generation,
            item,
            Uri.file(path),
            start,
            transfers: transfers,
            fileKey: fileKey,
          );
        } catch (error, stack) {
          if (_stale(generation) || _cancelled(error)) return;
          _log.warning('Could not open $item at $path', error, stack);
          _failLocal(path);
        }
      case MissingFile(:final path):
        _failMissing(generation, path);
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
      final warmed = prepared?.candidateFor(item.id);
      final found =
          options ??
          (torrent == null && warmed == null
              ? await find(item, _cancel!)
              : null);
      if (_stale(generation)) return;
      candidate = torrent ?? warmed ?? found?.best;
      if (candidate == null) {
        throw const _Problem("Couldn't find a torrent for this.");
      }
      _update(generation, (s) => s.copyWith(options: found));
      if (torrent == null && warmed == null) {
        final concern = compromise?.call(candidate);
        if (concern != null) {
          return _offerCompromise(generation, item, candidate, concern, found);
        }
      }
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

  /// Nobody reviewed [candidate], so it starts only once the viewer has had
  /// a moment to choose instead, as a failed torrent's replacement does, or
  /// accepts it where settings turn countdowns off.
  void _offerCompromise(
    int generation,
    PlaybackItem item,
    TorrentCandidate candidate,
    String concern,
    TorrentResolution? found,
  ) {
    final delay = promptDelay();
    _log.info(
      delay == null
          ? 'Holding $item for the viewer to accept '
                '${candidate.release.name}: $concern'
          : 'Playing $item from ${candidate.release.name} in '
                '${delay.inSeconds}s unless the viewer chooses: $concern',
    );
    _promptSwitch(
      generation,
      StreamStatus(
        stage: StreamStage.failed,
        torrent: candidate,
        problem: concern,
        options: found,
      ),
      candidate,
      delay,
    );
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
