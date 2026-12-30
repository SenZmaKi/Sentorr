part of 'planner.dart';

extension _EnqueueDownload on DownloadPlanner {
  /// Queues [item] from [candidate]. Right before it is, once nothing but
  /// the queue can refuse it, [makeWay] clears what it replaces; by default
  /// what a failed download left. [paused], asked after that, queues it
  /// paused.
  Future<void> _enqueue(
    PlaybackItem item,
    TorrentCandidate candidate, {
    required LibraryOrigin origin,
    String? reason,
    CancelToken? cancel,
    Uint8List? existingMetadata,
    String? directory,
    TorrentStorage storage = TorrentStorage.temporary,
    int? fileIndex,
    bool reuse = false,
    bool checkDisk = true,
    Future<void> Function()? makeWay,
    bool Function()? paused,
  }) async {
    cancel?.throwIfCancellationRequested();
    if (cancel == null &&
        origin == LibraryOrigin.manual &&
        item.series != null &&
        item.season != null) {
      await _ref
          .read(downloadQueueProvider)
          .startBatch('${item.series!.id}:season:${item.season}');
    }
    // The queue would refuse it anyway; say why before fetching anything.
    if (origin != LibraryOrigin.manual && _batchCancelled(item)) {
      throw const DownloadPlanException(
        'You cancelled this season. Choose a torrent to download it anyway.',
      );
    }
    final engine = _ref.read(torrentEngineProvider);
    final release = candidate.release;
    final planner = 'plan:${item.id}';
    _log.info('Preparing $item from ${release.name}');
    final metadata =
        existingMetadata ??
        await _ref
            .read(torrentMetadataProvider)
            .fetch(release, cancel ?? CancelToken());
    cancel?.throwIfCancellationRequested();
    final source = TorrentSource.metadata(
      metadata,
      expectedInfoHash: release.infoHash,
      trackers: release.trackers,
    );
    final String hash;
    if (reuse && storage == TorrentStorage.temporary) {
      hash = release.infoHash.toLowerCase();
      await engine.retain(hash, owner: planner);
    } else {
      hash = await engine.add(
        source,
        owner: planner,
        directory: directory ?? _ref.read(torrentDirectoryProvider),
        storage: storage,
      );
    }
    try {
      final timeout = _ref
          .read(settingsProvider)
          .streaming
          .metadataTimeoutSeconds;
      final files = await whilePlanning(
        engine.metadata(hash, timeout: Duration(seconds: timeout)),
        cancel,
      );
      cancel?.throwIfCancellationRequested();
      final file = fileIndex != null
          ? files
                .where(
                  (f) => f.index == fileIndex && !f.isPadFile && f.length > 0,
                )
                .firstOrNull
          : playableFile(
              files,
              item,
              pack: candidate.requiresFileSelection,
              seriesPack: release.isSeriesPack,
              episodeMapping: release.episodeMapping,
            );
      if (file == null) {
        throw DownloadPlanException(_lacks(item));
      }
      final layout = layoutFor(item, _rootFor(release), file.path);
      if (storage == TorrentStorage.cached &&
          p.equals(
            p.normalize(p.absolute(directory!)),
            p.normalize(p.absolute(layout.directory)),
          )) {
        throw const DownloadPlanException(
          'Choose a Downloads folder outside this torrent cache folder.',
        );
      }
      final budget = _ref.read(downloadBudgetProvider);
      final String id;
      try {
        // Waiting behind another download's budget question stops on
        // cancel; room held as it does is released below.
        await whilePlanning(
          budget.hold(
            item,
            file.length,
            origin,
            cancel: cancel,
            root: checkDisk ? p.dirname(layout.directory) : null,
            // What a stream already fetched moves over with it.
            has: engine.torrent(hash)?.bytesOf(file.index) ?? 0,
          ),
          cancel,
        );
        cancel?.throwIfCancellationRequested();
        if (makeWay != null) {
          await makeWay();
        } else {
          await _dropFailed(
            item,
            release,
            file.index,
            p.join(layout.directory, layout.name),
          );
        }
        cancel?.throwIfCancellationRequested();
        id = await _ref
            .read(downloadQueueProvider)
            .enqueue(
              cancelled: () => cancel?.isCancelled ?? false,
              paused: paused?.call() ?? false,
              TorrentDownloadJob(
                title: item.label,
                batchId: item.series == null || item.season == null
                    ? null
                    : '${item.series!.id}:season:${item.season}',
                torrentData: metadata,
                trackers: release.trackers,
                destinationDirectory: layout.directory,
                selectedFileIndices: [file.index],
                renamedFiles: {file.index: layout.name},
                background: origin != LibraryOrigin.manual,
              ),
            )
            // Cancelled while the queue was busy: report it as cancelled.
            .catchError(
              (Object _) => throw cancel!.cancelError!,
              test: (error) => error is EnqueueCancelled,
            );
        await _ref
            .read(libraryProvider.notifier)
            .add(
              LibraryEntry(
                item: item,
                downloadId: id,
                release: release,
                fileIndex: file.index,
                path: p.join(layout.directory, layout.name),
                addedAt: DateTime.now(),
                origin: origin,
                reason: reason,
                bytes: file.length,
              ),
            );
      } finally {
        budget.release(item.id);
      }
      _log.info('Queued $item as ${p.join(layout.directory, layout.name)}');
      // Hold the torrent until the download does, so its metadata is reused.
      final queued = _ref
          .read(downloadQueueProvider)
          .items
          .where((d) => d.id == id)
          .firstOrNull;
      // Removed already, e.g. its season was cancelled meanwhile.
      if (queued == null) return;
      if (queued.status == DownloadStatus.paused) {
        if (reuse && engine.torrent(hash)?.storage != TorrentStorage.kept) {
          await engine.move(hash, layout.directory);
        }
        return;
      }
      await engine.states
          .map(
            (_) => engine
                .torrent(hash)
                ?.owners
                .any((owner) => owner.startsWith('download:$id:')),
          )
          .firstWhere((held) => held != false)
          .timeout(Duration(seconds: reuse ? 35 : 10), onTimeout: () => null);
    } finally {
      await engine.release(hash, planner);
    }
  }

  String _rootFor(TorrentRelease release) => saveRootFor(
    release,
    root: _ref.read(downloadsDirectoryProvider),
    library: _ref.read(libraryProvider),
    downloads: _ref.read(downloadQueueProvider).items,
  );
}

/// The Downloads folder [release] is saved under: the one its active
/// download of another file uses, since a torrent has one save folder,
/// else [root]. Changing the folder mid-pack keeps the pack whole.
String saveRootFor(
  TorrentRelease release, {
  required String root,
  required List<LibraryEntry> library,
  required List<DownloadItem> downloads,
}) {
  final hash = release.infoHash.toLowerCase();
  final byId = {for (final d in downloads) d.id: d};
  for (final entry in library) {
    if (entry.infoHash.toLowerCase() != hash) continue;
    final download = byId[entry.downloadId];
    if (download == null || download.status.isTerminal) continue;
    final existing = p.dirname(entry.saveDirectory);
    if (!p.equals(existing, root)) {
      _log.info(
        'Saving ${release.name} to $existing, where its download already '
        'is, rather than $root',
      );
    }
    return existing;
  }
  return root;
}
