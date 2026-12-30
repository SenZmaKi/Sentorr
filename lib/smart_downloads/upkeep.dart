import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import 'backoff.dart';
import 'providers.dart';

final _log = Logger('sentorr.smart_downloads');

/// Whether any of the viewer's own downloads is unfinished.
bool viewerDownloading(Ref ref) => ref
    .read(downloadQueueProvider)
    .items
    .any(
      (d) =>
          !d.job.background &&
          !d.status.isTerminal &&
          d.status != DownloadStatus.paused &&
          d.detail != DownloadDetail.stalled &&
          !d.hasFinishedDownloading,
    );

/// Deletes smart downloads that were watched or failed; failed ones wait in
/// [backoff] before they are picked again.
Future<void> evictSmartDownloads(Ref ref, PickBackoff backoff) async {
  final reserve = ref.read(smartReserveProvider);
  for (final e in reserve.failed) {
    final wait = backoff.failed(e.id);
    _log.info(
      'Replacing ${e.item}: its download failed; '
      'it may be picked again in ${wait.inMinutes} minutes',
    );
  }
  final gone = {...reserve.watched, ...reserve.failed}.map((e) => e.id);
  if (gone.isEmpty) return;
  _log.info('Evicting ${gone.length} watched or failed smart downloads');
  await ref.read(libraryProvider.notifier).removeAll(gone.toSet());
}

/// Turned off, unfinished smart downloads go; finished ones stay.
Future<void> dropUnfinishedSmartDownloads(Ref ref) async {
  final downloads = {
    for (final d in ref.read(downloadsProvider).value ?? const []) d.id: d,
  };
  final unfinished = {
    for (final e in ref.read(libraryProvider))
      if (e.origin == LibraryOrigin.smart &&
          offlineStateOf(e, downloads[e.downloadId]) is! Downloaded)
        e.id,
  };
  if (unfinished.isEmpty) return;
  _log.info('Dropping ${unfinished.length} unfinished smart downloads');
  await ref
      .read(libraryProvider.notifier)
      .removeAll(unfinished, unfinished: true);
}
