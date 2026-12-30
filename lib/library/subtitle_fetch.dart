part of 'subtitles.dart';

/// One download's turn: which subtitles its torrent has for it, fetching
/// them, and keeping copies beside the video.
extension _SubtitleFetch on LibrarySubtitles {
  Future<void> _save(LibraryEntry entry, CancelToken cancel) async {
    final data =
        await localMetadata(_ref, entry) ??
        await _ref.read(torrentMetadataProvider).fetch(entry.release, cancel);
    cancel.throwIfCancellationRequested();
    final files = filesInMetadata(data);
    final video = files.where((f) => f.index == entry.fileIndex).firstOrNull;
    final sidecars = video == null
        ? const <TorrentStreamFile>[]
        : subtitleFiles(
            files,
            video,
            entry.item,
            episodeMapping: entry.release.episodeMapping,
          );
    if (sidecars.isEmpty) return _record(entry, const []);
    final names = subtitleNames(
      sidecars,
      video: entry.path,
      torrentVideo: video!.path,
    );
    final contents = await _fetch(entry, data, names.keys.toSet(), cancel);
    if (!_stays(entry)) return;
    final folder = p.dirname(entry.path);
    final written = <File>[];
    try {
      for (final MapEntry(key: index, value: name) in names.entries) {
        final file = File(p.join(folder, name));
        // One the viewer put there themselves stays theirs.
        if (await file.exists()) continue;
        written.add(file);
        await file.writeAsBytes(contents[index]!, flush: true);
      }
      if (_stays(entry)) {
        await _record(entry, [for (final f in written) p.basename(f.path)]);
        _log.info('Saved ${written.length} subtitles for ${entry.item}');
        return;
      }
    } on Object {
      await _discard(written);
      rethrow;
    }
    // Deleted or replaced while they were written.
    await _discard(written);
  }

  /// [indices]' contents, from the torrent [data] describes. A download or
  /// stream already holding it is shared; otherwise it goes to a temporary
  /// folder the engine deletes, so the library's own files are never at
  /// stake.
  Future<Map<int, Uint8List>> _fetch(
    LibraryEntry entry,
    Uint8List data,
    Set<int> indices,
    CancelToken cancel,
  ) async {
    final engine = _ref.read(torrentEngineProvider);
    final owner = 'subtitles:${entry.id}';
    await engine.start();
    final hash = await engine.add(
      TorrentSource.metadata(
        data,
        expectedInfoHash: entry.infoHash,
        trackers: entry.release.trackers,
      ),
      owner: owner,
      directory: _ref.read(appPathsProvider).streamCacheDirectory.path,
      storage: TorrentStorage.temporary,
    );
    final arrived = Completer<TorrentSnapshot>();
    StreamSubscription<List<TorrentSnapshot>>? updates;
    void look(TorrentSnapshot? torrent) {
      if (torrent == null || arrived.isCompleted) return;
      if (indices.every(
        (i) =>
            i < torrent.files.length &&
            torrent.bytesOf(i) >= torrent.files[i].length,
      )) {
        arrived.complete(torrent);
      }
    }

    try {
      cancel.throwIfCancellationRequested();
      await engine.metadata(hash, timeout: timeout);
      await engine.fetch(hash, owner, indices);
      updates = engine.states.listen(
        (all) => look(all.where((t) => t.infoHash == hash).firstOrNull),
        onError: (Object error, StackTrace stack) {
          if (!arrived.isCompleted) arrived.completeError(error, stack);
        },
      );
      look(engine.torrent(hash));
      final torrent = await Future.any([
        arrived.future,
        cancel.whenCancel.then<TorrentSnapshot>((error) => throw error),
      ]).timeout(timeout);
      return {
        for (final index in indices)
          index: await _read(torrent, torrent.files[index]),
      };
    } finally {
      await updates?.cancel();
      await engine.release(hash, owner);
    }
  }

  Future<Uint8List> _read(TorrentSnapshot torrent, TorrentStreamFile file) {
    final path = p.normalize(p.join(torrent.savePath, file.path));
    if (!p.isWithin(p.normalize(torrent.savePath), path)) {
      throw FormatException('Subtitle outside its torrent', file.path);
    }
    return File(path).readAsBytes();
  }

  /// Whether [entry] is still the download in the library, and staying.
  bool _stays(LibraryEntry entry) =>
      !_disposed &&
      entry.sameFile(_ref.read(libraryProvider.notifier).entry(entry.id)) &&
      !_ref.read(torrentGuardProvider).deleting(entry.infoHash);

  /// Remembers [names] as [entry]'s, which also says it was looked at.
  Future<void> _record(LibraryEntry entry, List<String> names) async {
    if (_disposed) return;
    final library = _ref.read(libraryProvider.notifier);
    final now = library.entry(entry.id);
    if (now == null || !entry.sameFile(now)) return;
    await library.update(now.withSubtitles(names));
  }

  Future<void> _discard(List<File> files) async {
    for (final file in files) {
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (error) {
        _log.info('Could not delete ${file.path}: ${error.message}');
      }
    }
  }
}
