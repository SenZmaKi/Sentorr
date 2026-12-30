part of 'torrent_playback.dart';

extension _TorrentPlaybackPeerSubtitles on TorrentPlayback {
  /// Lists the subtitles [peer] has beside the playing download. They are
  /// kept as files while it plays, as the player takes them best.
  Future<void> _showPeerSubtitles(int generation, PeerFile peer) async {
    final fetch = peer.subtitles;
    if (fetch == null) return;
    Directory? folder;
    try {
      final received = await fetch();
      if (received.isEmpty || _stale(generation)) return;
      folder = await Directory.systemTemp.createTemp('sentorr-subtitles-');
      final files = <File>[], taken = <String>{};
      for (final (:label, :bytes) in received) {
        final base = safeName(label);
        var name = base;
        for (var n = 2; !taken.add(name.toLowerCase()); n++) {
          name = '$base $n';
        }
        final file = File(p.join(folder.path, 'video.$name.srt'));
        await file.writeAsBytes(bytes);
        files.add(file);
      }
      if (_stale(generation)) return;
      _peerSubtitles = folder;
      folder = null;
      _log.info('${files.length} subtitles from ${peer.deviceName}');
      subtitles.showSaved('video', files);
    } on Object catch (error) {
      _log.info('Could not show subtitles from ${peer.deviceName}: $error');
    } finally {
      if (folder != null) await _deleteSubtitles(folder);
    }
  }

  Future<void> _deleteSubtitles(Directory folder) async {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException catch (error) {
      _log.info('Could not delete ${folder.path}: ${error.message}');
    }
  }
}
