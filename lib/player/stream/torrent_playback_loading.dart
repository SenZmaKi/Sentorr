part of 'torrent_playback.dart';

extension _TorrentPlaybackLoading on TorrentPlayback {
  /// Plays a finished download from [uri]: a file here, or a paired
  /// device's through the loopback proxy.
  Future<void> _playLocal(
    int generation,
    PlaybackItem item,
    Uri uri,
    Duration? start, {
    String? peer,
    String? fileKey,
    bool buffered = false,
    Stream<TorrentStreamState>? transfers,
  }) async {
    _log.info('Playing $item from ${peer ?? uri.toFilePath()}');
    status.value = StreamStatus(
      stage: StreamStage.preparing,
      localFile: buffered
          ? null
          : (peer == null ? uri.toFilePath() : uri.toString()),
      peer: peer,
      fileKey: peer == null ? fileKey : _peerFile?.fileKey,
    );
    _transfer = transfers?.listen(
      (transfer) => _update(generation, (s) => s.copyWith(transfer: transfer)),
    );
    await outputReady();
    if (_stale(generation)) return;
    await _adapter.configure(streaming: buffered);
    if (_stale(generation)) return;
    _local = true;
    _openingGeneration = generation;
    try {
      await _player.open(
        Media(uri.toString(), start: start),
        play: canAutoplay(),
      );
    } finally {
      if (_openingGeneration == generation) _openingGeneration = null;
    }
    if (!_stale(generation)) {
      audio.opened();
      subtitles.opened();
      if (peer == null) unawaited(showSavedSubtitles());
      final peerSource = _peerFile;
      if (peer != null && peerSource != null) {
        unawaited(_showPeerSubtitles(generation, peerSource));
      }
      if (peerSource?.captionData case final data?) {
        subtitles.restoreExternal(
          data,
          title: peerSource?.captionTitle,
          enabled: peerSource?.captionsEnabled ?? false,
        );
      }
    }
    _update(generation, (s) => s.copyWith(stage: StreamStage.streaming));
  }

  /// Streams [candidate], choosing [fileIndex] when the download knows it.
  Future<void> _stream(
    int generation,
    PlaybackItem item,
    TorrentCandidate candidate, {
    Duration? resume,
    int? fileIndex,
    bool race = false,
  }) async {
    _update(
      generation,
      (s) => s.copyWith(stage: StreamStage.connecting, torrent: candidate),
    );
    final clock = Stopwatch()..start();
    final cancel = _cancel!;
    final rendererReady = Future<void>.sync(outputReady);
    // Observe early errors now, then propagate them when media is opened.
    unawaited(rendererReady.then<void>((_) {}, onError: (Object _) {}));
    final pending = prepared?.take(item.id, candidate.release.infoHash);
    if (race) _watchStart(generation, item, candidate, resume);
    if (pending != null) {
      _pendingPreparation = pending;
      try {
        final held = await Future.any([
          pending.ready,
          cancel.whenCancel.then<ParkedStream>((error) => throw error),
        ]);
        if (_stale(generation)) return;
        _session = held.session;
        _pendingPreparation = null;
        await pending.claimed();
        if (_stale(generation)) return;
        _served = held.stream;
        _candidate = candidate;
        _watchTransfer(generation, held.session);
        await Future.any([
          rendererReady,
          cancel.whenCancel.then<void>((error) => throw error),
        ]);
        if (_stale(generation)) return;
        await _openStream(generation, held.stream, resume);
        _streaming(generation, candidate);
        return;
      } on Object {
        // Let the normal playback failure/recovery path handle preparation errors.
        rethrow;
      }
    }
    final acquired = await Future.wait<Object>([
      configFor(candidate.release),
      fetchMetadata(candidate.release, cancel),
      engine.start().then((_) => true),
    ]);
    final config = acquired[0] as TorrentStreamConfig;
    if (_stale(generation)) return;
    final session = _session = TorrentStreamSession(
      engine: engine,
      config: config,
    );
    _watchTransfer(generation, session);
    final release = candidate.release;
    _log.info(
      'Streaming $item from ${release.name} '
      '(${release.infoHash}, ${release.seeders} seeders)',
    );
    final files = await session.open(
      TorrentSource.metadata(
        acquired[1] as Uint8List,
        expectedInfoHash: release.infoHash,
        trackers: release.trackers,
      ),
    );
    if (_stale(generation)) return;
    _log.info(
      'Metadata: ${files.length} files in ${clock.elapsedMilliseconds}ms',
    );
    final file =
        files.where((f) => f.index == fileIndex).firstOrNull ??
        playableFile(
          files,
          item,
          pack: candidate.requiresFileSelection,
          seriesPack: release.isSeriesPack,
          episodeMapping: release.episodeMapping,
        );
    if (file == null) {
      _log.info(
        'No playable file among: '
        '${files.map((f) => f.path).take(20).join(', ')}',
      );
      throw _Problem(
        item.isEpisode
            ? "This torrent doesn't contain the episode."
            : "This torrent doesn't contain a playable video.",
      );
    }
    _log.info('Chose ${file.path} (${_mib(file.length)})');
    _update(generation, (s) => s.copyWith(stage: StreamStage.preparing));
    final stream = await session.prepareFile(file.index);
    if (_stale(generation)) return;
    _served = stream;
    _candidate = candidate;
    await Future.any([
      rendererReady,
      cancel.whenCancel.then<void>((error) => throw error),
    ]);
    if (_stale(generation)) return;
    await _openStream(generation, stream, resume);
    _streaming(generation, candidate);
    _log.info('Playing $item after ${clock.elapsedMilliseconds}ms');
  }

  /// [candidate] opened, so an earlier failure of it no longer counts.
  void _streaming(int generation, TorrentCandidate candidate) => _update(
    generation,
    (s) => s.copyWith(
      stage: StreamStage.streaming,
      failed: {...s.failed}..remove(candidate.release.infoHash),
    ),
  );

  /// Mirrors [session]'s transfer, logging its timeline and each start.
  void _watchTransfer(int generation, TorrentStreamSession session) {
    final initial = engine.torrent(session.infoHash ?? '');
    int? receivedAtStart = initial?.receivedBytes;
    int? uploadedAtStart = initial?.uploadedBytes;
    var lastIndexStatus = '', lastStartup = '';
    _transfer = session.states.listen((transfer) {
      if (transfer.indexStatus.isNotEmpty &&
          transfer.indexStatus != lastIndexStatus) {
        lastIndexStatus = transfer.indexStatus;
        _log.info(
          'Downloaded timeline: $lastIndexStatus (${transfer.selectedFile?.path})',
        );
      }
      // Only settled starts: progress lines would flood the log.
      final startup = transfer.startupStatus;
      if (startup != lastStartup && !startup.startsWith('starting')) {
        lastStartup = startup;
        if (startup.isNotEmpty) {
          _log.info(
            'Playback start $startup '
            '(${transfer.connectedPeers} peers, '
            '${_mib(transfer.downloadBytesPerSecond)}/s)',
          );
        }
      }
      // libtorrent stops a torrent on a storage error such as a full disk;
      // the session's state does not carry it, so reads would only time out.
      final storageError = engine.torrent(session.infoHash ?? '')?.error;
      if ((transfer.phase == TorrentStreamPhase.failed ||
              storageError != null) &&
          !_stale(generation)) {
        final item = _item;
        if (item != null) {
          _fail(
            generation,
            item,
            _candidate,
            transfer.failure ??
                (storageError == null
                    ? const _Problem('The torrent stopped unexpectedly.')
                    : _StorageFailure(storageError)),
            null,
          );
        }
        return;
      }
      receivedAtStart ??= transfer.receivedBytes;
      uploadedAtStart ??= transfer.uploadedBytes;
      _update(
        generation,
        (s) => s.copyWith(
          transfer: transfer,
          receivedAtStart: receivedAtStart,
          uploadedAtStart: uploadedAtStart,
        ),
      );
    });
  }

  Future<void> _openStream(
    int generation,
    TorrentStream stream,
    Duration? start,
  ) async {
    final session = _session!;
    // Named before it opens, so its remembered delays are in place first.
    _update(
      generation,
      (s) => s.copyWith(
        fileKey: torrentFileKey(
          _candidate!.release.infoHash,
          stream.file.index,
        ),
      ),
    );
    share?.call(SharedStream(_item!, _candidate!, session, stream));
    final files = await engine.metadata(session.infoHash!);
    if (_stale(generation)) return;
    subtitles.watch(
      session,
      subtitleFiles(
        files,
        stream.file,
        _item!,
        episodeMapping: _candidate!.release.episodeMapping,
      ),
    );
    _downloadAhead?.close();
    // Size the urgent window before the player's first read. Download-ahead
    // begins once the player is reading; the engine holds it during startup.
    if (_item!.runtime case final runtime?) {
      await session.setMediaDuration(runtime);
      if (_stale(generation)) return;
    }
    _openingGeneration = generation;
    try {
      await _adapter.open(
        stream,
        start: start,
        isCurrent: () => !_stale(generation),
        pieceTimeout: session.config.pieceTimeout,
        canAutoplay: () => canAutoplay(),
      );
      if (!_stale(generation)) {
        final settings = _adapter.settings?.call();
        if (settings != null) {
          session.setDownloadAheadMinutes(
            settings.limitDownloadAhead ? settings.downloadAheadMinutes : 0,
          );
        }
        _downloadAhead = DownloadAhead(_player, session);
        audio.opened();
        subtitles.opened();
        _restorePeerCaptions(_fallbackOrigin);
      }
    } finally {
      if (_openingGeneration == generation) _openingGeneration = null;
    }
  }
}
