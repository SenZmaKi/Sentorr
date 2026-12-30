part of 'copies.dart';

/// One go at a copy: room, transfer, check, then its place in the library.
extension _CopyRun on PeerCopies {
  static const _tick = Duration(milliseconds: 250);

  Future<void> _copy(_CopyJob job) async {
    if (!_wanted(job)) return;
    if (_park(job)) return;
    final copy = job.copy;
    final request = job.request = PeerRequest();
    final partial = File(PeerCopies._partial(job.entry));
    final metadata = File('${partial.path}.json');
    var shown = DateTime.now();
    var again = false;
    try {
      await _ref
          .read(downloadBudgetProvider)
          .fit(job.entry, cancel: job.budget);
      if (!_wanted(job) || _park(job)) return;
      final route = _ref.read(peersProvider.notifier).route(copy.deviceId);
      if (route == null) {
        throw PeerException("${copy.deviceName} can't be reached");
      }
      job.transferring = true;
      final bool transferred;
      try {
        transferred = await transferPeerCopy(
          _ref.read(syncServiceProvider).client,
          route,
          copy,
          partial,
          attempt: request,
          stall: stallTimeout,
          wanted: () => _wanted(job),
          paired: () =>
              _ref
                  .read(peersProvider.notifier)
                  .route(copy.deviceId)
                  ?.fingerprint ==
              route.fingerprint,
          progress: (have) {
            // Held: stop here, keeping what arrived.
            if (request.isCancelled && _wanted(job)) {
              throw const PeerException('Request cancelled');
            }
            if (DateTime.now().difference(shown) <= _tick) return;
            shown = DateTime.now();
            if (!_wanted(job)) return;
            job.progress = (have / copy.media.size).clamp(0, 1).toDouble();
            _show(job);
          },
        );
      } finally {
        job.transferring = false;
      }
      if (!transferred) return;
      if (!_wanted(job)) return;
      // Without the torrent's details here or online, the copy joins
      // unchecked and the library audit checks it once they can be had.
      final integrity = _ref.read(libraryIntegrityProvider);
      final data = await integrity.metadata(job.entry);
      if (data != null) {
        await integrity.verify(job.entry, partial.path, data);
      }
      final verifiedAt = data == null ? null : DateTime.now();
      if (!_wanted(job)) return;
      await _dropFailed(job.entry);
      if (!_wanted(job)) return;
      final target = File(job.entry.path);
      await publishCopy(partial, job.entry.path);
      if (await metadata.exists()) await metadata.delete();
      if (!_wanted(job)) {
        if (await target.exists()) await target.delete();
        return;
      }
      // As it now is: the viewer may have taken it over meanwhile.
      final entry = job.entry;
      await _ref
          .read(libraryProvider.notifier)
          .add(
            LibraryEntry(
              item: entry.item,
              downloadId: entry.downloadId,
              release: entry.release,
              fileIndex: entry.fileIndex,
              path: entry.path,
              addedAt: DateTime.now(),
              origin: entry.origin,
              reason: entry.reason,
              verifiedAt: verifiedAt,
              bytes: entry.bytes,
            ),
          );
      _log.info('Copied ${entry.item} from ${copy.deviceName}');
    } on DownloadBudgetFull catch (error) {
      _log.info('No room to copy ${job.entry.item}: $error');
      // Nobody was asked about a full drive, unlike a full budget.
      if (error is DownloadDiskFull && _wanted(job) && !job.entry.automatic) {
        await _fail(job, error);
        ErrorReports.report("Couldn't copy ${job.entry.item.name}", error);
      }
    } catch (error, stack) {
      if (!_wanted(job)) return;
      // The partial file stays, so trying again resumes it.
      if (request.isCancelled) {
        again = true;
        if (!_park(job)) _queue(job);
        return;
      }
      await _fail(job, error);
      ErrorReports.report(
        "Couldn't copy ${job.entry.item.name} from ${copy.deviceName}",
        error,
        stack,
      );
    } finally {
      request.cancel();
      if (!again && !job.parked && _wanted(job)) {
        _jobs.remove(job.entry.id);
        _ref.read(copyingProvider.notifier).end(job.entry.id);
      }
    }
  }

  /// Deletes what a failed download of the same item left under another
  /// name, which nothing would list once the copy takes its place.
  Future<void> _dropFailed(LibraryEntry entry) async {
    final library = _ref.read(libraryProvider.notifier);
    final old = library.entry(entry.id);
    if (old == null || p.equals(old.path, entry.path)) return;
    try {
      await library.removeEntries([old], unfinished: true);
    } on Object catch (error) {
      _log.warning('Could not delete the failed ${old.path}', error);
    }
  }

  /// Sets [job] aside while automatic copies are held, leaving the queue to
  /// others; true when it was.
  bool _park(_CopyJob job) {
    final hold = _holdOn(job);
    if (hold == null) return false;
    _log.info('${job.entry.item} waits to copy: ${hold.name}');
    job.parked = true;
    _show(job);
    return true;
  }

  /// Lists the viewer's own failed copy, to try again or discard. Automatic
  /// ones are picked again on their own.
  Future<void> _fail(_CopyJob job, Object error) async {
    if (job.entry.automatic) return;
    var bytes = 0;
    try {
      final partial = File(PeerCopies._partial(job.entry));
      if (await partial.exists()) bytes = await partial.length();
    } on FileSystemException catch (error) {
      _log.info('Could not size the partial copy: ${error.message}');
    }
    if (!_wanted(job)) return;
    _failed[job.entry.id] = job.copy;
    _ref
        .read(failedCopiesProvider.notifier)
        .add(
          FailedCopy(
            job.entry,
            from: job.copy.deviceName,
            error: '$error',
            partialBytes: bytes,
          ),
        );
  }
}
