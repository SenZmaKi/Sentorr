part of 'torrent_playback.dart';

extension _TorrentPlaybackBackup on TorrentPlayback {
  /// Races the torrent about to start against the next best, unless the
  /// viewer picked it themselves or the automatic switches are spent.
  void _watchStart(
    int generation,
    PlaybackItem item,
    TorrentCandidate candidate,
    Duration? start,
  ) {
    final prepared = this.prepared;
    if (prepared == null || _autoSwitches >= TorrentPlayback.maxAutoSwitches) {
      return;
    }
    final hash = candidate.release.infoHash;
    _backup = BackupStream(
      item: item,
      prepared: prepared,
      grace: backupGrace,
      start: () {
        final s = status.value;
        final startup = s?.transfer.startupStatus ?? '';
        return (
          settled:
              _stale(generation) ||
              startup.startsWith('ready') ||
              _player.state.position >
                  (start ?? Duration.zero) + const Duration(seconds: 1),
          waiting: startup.isEmpty || startup.startsWith('starting'),
          receivedBytes: s?.receivedBytes ?? 0,
          bytesPerSecond: s?.transfer.downloadBytesPerSecond ?? 0,
        );
      },
      findNext: (tried) async {
        var options = status.value?.options;
        if (options == null) {
          // A torrent saved for resuming comes without alternatives.
          options = await find(item, _cancel!);
          _update(generation, (s) => s.copyWith(options: options));
        }
        final failed = status.value?.failed ?? const <String>{};
        // Never settles for less than the first one did without asking.
        final accepted = compromise?.call(candidate) != null;
        return options.candidates.where((c) {
          final other = c.release.infoHash;
          return other != hash &&
              !failed.contains(other) &&
              !tried.contains(other) &&
              (accepted || compromise?.call(c) == null);
        }).firstOrNull;
      },
      onTrying: (backup) =>
          _update(generation, (s) => s.copyWith(tryingBackup: backup != null)),
      takeOver: (backup) {
        if (_stale(generation)) return;
        _autoSwitches++;
        _update(generation, (s) => s.copyWith(failed: {...s.failed, hash}));
        unawaited(_switch(backup));
      },
    );
  }

  void _dropBackup() {
    _backup?.discard();
    _backup = null;
  }
}
