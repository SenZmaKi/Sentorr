import 'dart:async';

import 'package:logging/logging.dart';

import '../downloads/models.dart';
import '../library/models.dart';
import '../smart_downloads/backoff.dart';

final _log = Logger('sentorr.following.downloads');

/// Series auto-downloads whose download failed. Each is tried again after a
/// wait, longer after each failure, and its series checked then; the
/// planner prefers another torrent to the one that failed.
class AutoDownloadRetries {
  AutoDownloadRetries(this._check, {DateTime Function()? now})
    : _backoff = PickBackoff(now: now);

  /// Runs a series' auto-download check.
  final void Function(String seriesId) _check;
  final PickBackoff _backoff;

  /// Failed downloads already counted, so one failure counts once.
  final _seen = <String>{};
  final _timers = <String, Timer>{};

  /// Whether [entry] is a series download that failed and may be retried
  /// now. A cancelled one, or a file deleted from disk, stays as it is.
  bool due(LibraryEntry entry, DownloadItem? download) =>
      entry.origin == LibraryOrigin.series &&
      download?.status == DownloadStatus.failed &&
      !_backoff.waiting(entry.id);

  /// Counts newly failed series downloads among [entries] and schedules a
  /// check of their series once their wait is over.
  void observe(
    Iterable<LibraryEntry> entries,
    Map<String, DownloadItem> downloads,
  ) {
    for (final entry in entries) {
      final series = entry.item.series?.id;
      final download = downloads[entry.downloadId];
      if (download != null && download.status != DownloadStatus.failed) {
        // A retry may reuse the download; its next failure counts again.
        _seen.remove(download.id);
        if (download.status == DownloadStatus.completed) {
          _backoff.succeeded(entry.id);
        }
      }
      if (series == null ||
          entry.origin != LibraryOrigin.series ||
          download?.status != DownloadStatus.failed ||
          !_seen.add(download!.id)) {
        continue;
      }
      final wait = _backoff.failed(entry.id);
      _log.info(
        'Download of ${entry.item} failed: ${download.error}; '
        'trying again in ${wait.inMinutes} minutes',
      );
      _timers[entry.id]?.cancel();
      _timers[entry.id] = Timer(wait, () {
        _timers.remove(entry.id);
        _check(series);
      });
    }
  }

  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
  }
}
