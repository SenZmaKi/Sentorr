part of 'torrent_playback.dart';

extension _TorrentPlaybackStandIn on TorrentPlayback {
  /// Gets a torrent going while the buffer of a device that went still plays,
  /// so the picture hardly stops when it runs out.
  void _checkPeerLink() {
    final peer = _peerFile, item = _item;
    final linked = peer?.linked;
    if (peer == null ||
        item == null ||
        linked == null ||
        _pinnedSource ||
        _peerRecovery != null ||
        status.value?.stage != StreamStage.streaming) {
      return;
    }
    final state = _player.state;
    if (_standsBy &&
        !_peerGone &&
        state.position - _lostAt > const Duration(seconds: 15)) {
      _log.info('${peer.deviceName} plays well; no torrent is needed');
      _dropStandIn();
    }
    final gone = _peerLoss.check(peer.url, linked: linked());
    if (gone != _peerGone) {
      _peerGone = gone;
      if (gone) {
        _log.info('${peer.deviceName} is gone; preparing to go on without it');
        unawaited(_startStandIn(item, peer));
      } else {
        _log.info('${peer.deviceName} is back');
        _dropStandIn();
      }
    }
    if ((_peerGone || _standInReady) && state.playing && state.buffering) {
      unawaited(_recoverPeer());
    }
  }

  Future<void> _startStandIn(PlaybackItem item, PeerFile peer) async {
    final prepared = this.prepared;
    if (prepared == null) return;
    final here = offline(item);
    if (here is LocalFile || here is DownloadTorrent) {
      _log.info('It goes on from the download here');
      return;
    }
    final kept = peer.cached ?? await _keptStream(item);
    final torrent = kept?.torrent ?? peer.torrent;
    if (torrent == null || !_peerGone || !identical(_peerFile, peer)) return;
    prepared.start(item, torrent, lifetime: const Duration(minutes: 10));
    final standIn = _peerStandIn = prepared.pending;
    _standInReady = false;
    final index = kept?.fileIndex ?? peer.fileIndex;
    try {
      final ready = await standIn!.ready;
      if (index != null && ready.stream.file.index != index) {
        _log.info('The torrent offers another file; starting it afresh');
        return prepared.discard(standIn);
      }
      _standInReady = identical(_peerStandIn, standIn) && _standsBy;
    } on Object {
      // Told where it is prepared; playback then starts it afresh.
    }
  }

  /// Whether what was started ahead is still there to take over.
  bool get _standsBy => switch (_peerStandIn) {
    final standIn? => prepared?.holds(standIn) ?? false,
    null => false,
  };

  void _dropStandIn() {
    if (_peerStandIn case final standIn?) prepared?.discard(standIn);
    _peerStandIn = null;
    _standInReady = false;
  }
}
