part of 'torrent_playback.dart';

extension _TorrentPlaybackPeerRecovery on TorrentPlayback {
  /// This device's kept stream, looked up only once a device has failed so
  /// discovery never waits on the cache.
  Future<CachedPlayback?> _keptStream(PlaybackItem item) async {
    try {
      final found = await cached(item);
      return found is CachedPlayback ? found : null;
    } on Object catch (error) {
      _log.info('No kept stream for $item: $error');
      return null;
    }
  }

  void _watchPeer() {
    _peerPositions = _player.stream.position.listen((position) {
      if (status.value?.stage == StreamStage.streaming &&
          position > Duration.zero) {
        final target = _peerSeekTarget;
        if (target != null &&
            (position - target).abs() > const Duration(seconds: 2)) {
          return;
        }
        _peerSeekTarget = null;
        _lastPosition = position;
      }
    });
    _peerEnds = _player.stream.completed.listen((_) {
      if (!cutShort || status.value?.stage != StreamStage.streaming) return;
      _log.info(
        'The video from ${_peerFile!.deviceName} ran out at '
        '${_player.state.position}',
      );
      unawaited(_recoverPeer());
    });
    _peerLinks = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkPeerLink(),
    );
    _peerWatchdog = PeerStallWatchdog(
      grace: peerStallGrace,
      sample: () =>
          _peerFile == null ||
              _pinnedSource ||
              _peerRecovery != null ||
              status.value?.stage != StreamStage.streaming
          ? null
          : (
              source: _peerFile!,
              position: _player.state.position,
              playing: _player.state.playing,
              completed: _player.state.completed,
            ),
      recover: () => unawaited(_recoverPeer()),
    );
  }

  void _restorePeerCaptions(PeerFile? source) {
    if (source?.captionData case final data?) {
      subtitles.restoreExternal(
        data,
        title: source?.captionTitle,
        enabled: source?.captionsEnabled ?? false,
      );
    }
  }

  Future<void> _recoverPeer() async {
    final original = _peerFile, currentItem = _item;
    if (original == null || currentItem == null || _peerRecovery != null) {
      return;
    }
    final caption = subtitles.embeddedTrack;
    final peer = original.withCaption(
      data: caption?.data == true ? caption!.id : null,
      title: caption?.title,
      enabled: subtitles.enabled,
    );
    _peerFile = peer;
    if (_pinnedSource) {
      final generation = _generation;
      final reachable = await (peer.available?.call() ?? Future.value(true))
          .timeout(const Duration(seconds: 3))
          .onError((_, _) => false);
      if (_stale(generation)) return;
      _fail(
        generation,
        currentItem,
        null,
        reachable
            ? const _Unplayable()
            : _Problem(
                "Couldn't get the video from ${peer.deviceName}. Check that "
                'both devices are on the same network.',
              ),
        null,
      );
      return;
    }
    final owner = Object();
    _peerRecovery = owner;
    // Long enough out of touch that waiting for it again is only silence.
    final gone = _peerGone || _standsBy;
    _peerGone = false;
    final resume = _lostAt = resumePosition;
    var generation = await _begin();
    if (generation == null || !identical(_peerRecovery, owner)) return;
    bool current() => identical(_peerRecovery, owner) && !_stale(generation!);
    void waiting(String label) {
      if (current()) {
        status.value = StreamStatus(
          stage: StreamStage.reconnecting,
          peer: peer.deviceName,
          problem: label,
        );
      }
    }

    waiting('Reconnecting to ${peer.deviceName}');
    try {
      final recovered =
          !gone &&
          peer.available != null &&
          await peerRecoveryPolicy.run(
            current: current,
            attempt: (timeout) async {
              final attemptGeneration = generation!;
              final reachable = await peer.available!();
              if (!current() || _stale(attemptGeneration)) return false;
              if (!reachable) return false;
              waiting('Waiting for video from ${peer.deviceName}');
              await _playLocal(
                attemptGeneration,
                currentItem,
                peer.url,
                resume,
                peer: peer.deviceName,
                buffered: peer.buffered,
              );
              final loaded = status.value!;
              waiting('Waiting for video from ${peer.deviceName}');
              final clock = Stopwatch()..start();
              while (current() &&
                  !_stale(attemptGeneration) &&
                  clock.elapsed < timeout) {
                final state = _player.state;
                if ((!canAutoplay() && state.duration > Duration.zero) ||
                    state.position > resume) {
                  status.value = loaded.copyWith(stage: StreamStage.streaming);
                  _lastPosition = state.position;
                  return true;
                }
                await Future<void>.delayed(const Duration(milliseconds: 50));
              }
              return false;
            },
            wait: (delay) async {
              if (!current()) return;
              generation = await _begin();
              if (generation == null || !identical(_peerRecovery, owner)) {
                return;
              }
              waiting('Reconnecting to ${peer.deviceName}');
              await Future.any([
                Future<void>.delayed(delay),
                _cancel!.whenCancel.then<void>((_) {}),
              ]);
            },
          );
      if (!current() || recovered) return;
      // Keep the saved position before stopping/replacing the failed player.
      _lastPosition = _start = resume;
      _failedPeers.add(peer.url);
      for (
        var candidate = 0;
        // What is ready beats opening another device's copy.
        candidate < 3 && peerLookup != null && !_standInReady;
        candidate++
      ) {
        PeerFile? replacement;
        try {
          replacement = await peerLookup!(
            currentItem,
            _failedPeers,
          ).timeout(const Duration(seconds: 3));
        } on Object catch (error) {
          _log.info('Peer recovery lookup failed: $error');
          break;
        }
        if (!current()) return;
        if (replacement == null || _failedPeers.contains(replacement.url)) {
          break;
        }
        _failedPeers.add(replacement.url);
        _peerFile = replacement.withCaption(
          data: peer.captionData,
          title: peer.captionTitle,
          enabled: peer.captionsEnabled,
        );
        generation = await _begin();
        if (generation == null || !identical(_peerRecovery, owner)) return;
        try {
          await _playLocal(
            generation!,
            currentItem,
            replacement.url,
            resume,
            peer: replacement.deviceName,
            buffered: replacement.buffered,
          ).timeout(const Duration(seconds: 4));
          return;
        } on Object catch (error) {
          _log.info('Peer ${replacement.deviceName} failed to open: $error');
          if (!current()) return;
        }
      }
      generation = await _begin();
      if (generation == null || !identical(_peerRecovery, owner)) return;
      _peerFile = null;
      _fallbackOrigin = peer;
      status.value = const StreamStatus(
        stage: StreamStage.connecting,
        problem: 'Device unavailable. Continuing on this device',
      );
      final local = offline(currentItem);
      if (local is LocalFile && File(local.path).existsSync()) {
        await _playLocal(
          generation!,
          currentItem,
          Uri.file(local.path),
          resume,
          transfers: local.transfers,
          fileKey: local.fileKey,
        );
        _restorePeerCaptions(peer);
      } else {
        // This device's own bytes first: its download, then its kept stream.
        final kept = local is DownloadTorrent
            ? null
            : peer.cached ?? await _keptStream(currentItem);
        if (!current()) return;
        final (candidate, fileIndex) = switch ((local, kept)) {
          (DownloadTorrent(:final torrent, :final fileIndex), _) => (
            torrent,
            fileIndex,
          ),
          (_, CachedPlayback(:final torrent, :final fileIndex)) => (
            torrent,
            fileIndex,
          ),
          _ => (peer.torrent, peer.fileIndex),
        };
        if (kept != null) {
          _log.info('Continuing $currentItem from its kept stream');
        }
        final selected = candidate ?? (await find(currentItem, _cancel!)).best;
        if (!current()) return;
        if (selected == null) {
          throw const _Problem('No torrent available for recovery');
        }
        await _stream(
          generation!,
          currentItem,
          selected,
          resume: resume,
          // A searched torrent's files are its own; choose by the item.
          fileIndex: candidate == null ? null : fileIndex,
        );
      }
    } catch (error, stack) {
      if (current()) _fail(generation!, currentItem, null, error, stack);
    } finally {
      if (identical(_peerRecovery, owner)) {
        _peerRecovery = null;
        // Kept until another device that took over has shown it can.
        if (_peerFile == null) _dropStandIn();
        _peerWatchdog.reset();
      }
    }
  }
}
