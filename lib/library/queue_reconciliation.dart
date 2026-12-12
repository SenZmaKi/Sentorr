import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../downloads/manager.dart';
import '../downloads/models.dart';
import 'notifier.dart';

final _log = Logger('sentorr.library.reconcile');

/// Brings the download queue and the library back in line after a crash.
/// Bootstrap runs it once the queue is restored, before anything queues.
final queueReconciliationProvider = Provider<QueueReconciliation>(
  QueueReconciliation.new,
);

class QueueReconciliation {
  QueueReconciliation(this._ref);
  final Ref _ref;

  /// Cancels unfinished downloads no library entry owns, e.g. one queued
  /// just before the app quit and its entry was saved, and deletes their
  /// partial files nothing else names. Entries whose download stopped
  /// meanwhile show as failed already, to retry or delete.
  Future<void> run() async {
    final queue = _ref.read(downloadQueueProvider);
    final entries = _ref.read(libraryProvider);
    final owned = {for (final e in entries) e.downloadId};
    final paths = {for (final e in entries) p.normalize(e.path)};
    final orphans = [
      for (final d in queue.items)
        if (!d.status.isTerminal &&
            !d.hasFinishedDownloading &&
            !owned.contains(d.id))
          d,
    ];
    final stopped = entries.where((e) {
      final d = queue.items.where((d) => d.id == e.downloadId).firstOrNull;
      return d?.status == DownloadStatus.cancelled;
    }).length;
    if (stopped > 0) {
      _log.info('$stopped library entries have cancelled downloads to retry');
    }
    if (orphans.isEmpty) return;
    _log.info(
      'Cancelling ${orphans.length} downloads no library entry owns, '
      'left by an interrupted queueing',
    );
    for (final orphan in orphans) {
      try {
        // The torrent may be shared with an entry's download: keep its files
        // and remove only the orphan's own, which no entry names.
        await queue.cancel(orphan.id);
        await _deletePartial(orphan.job, paths);
      } on Object catch (error) {
        _log.warning('Could not cancel orphaned ${orphan.job.title}', error);
      }
    }
  }

  Future<void> _deletePartial(TorrentDownloadJob job, Set<String> kept) async {
    for (final index in job.selectedFileIndices) {
      final name = job.renamedFiles[index];
      if (name == null) continue;
      final path = p.normalize(p.join(job.destinationDirectory, name));
      if (kept.contains(path) || !p.isWithin(job.destinationDirectory, path)) {
        continue;
      }
      final file = File(path);
      if (await file.exists()) {
        _log.info('Deleting orphaned partial file $path');
        await file.delete();
      }
    }
  }
}
