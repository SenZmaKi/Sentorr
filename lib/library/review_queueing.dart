part of 'download_review.dart';

/// Queues the picks of a review that is not a season's, one at a time.
/// Returns the items queued. Each may be cancelled on its own until it is;
/// throws when any fails.
Future<List<PlaybackItem>> _queuePicks(
  Ref ref,
  List<SeasonPick> picks,
  Map<String, CancelToken> cancels,
) async {
  final planner = ref.read(downloadPlannerProvider);
  final pending = ref.read(pendingDownloadsProvider.notifier);
  for (final pick in picks) {
    final id = pick.item.id;
    pending.set(
      PendingDownload(
        pick.item,
        PendingStage.preparing,
        cancel: () {
          _log.info('Cancelled preparing ${pick.item}');
          cancels[id]!.cancel('Download cancelled');
          pending.end(id);
        },
      ),
    );
  }
  final queued = <PlaybackItem>[];
  final failed = <PlaybackItem, Object>{};
  for (final pick in picks) {
    final cancel = cancels[pick.item.id]!;
    try {
      if (cancel.isCancelled) continue;
      // Asked for by itself now, whatever was cancelled with its season.
      if ((pick.item.series, pick.item.season) case (
        final series?,
        final season?,
      )) {
        await ref
            .read(downloadQueueProvider)
            .startBatch('${series.id}:season:$season');
      }
      final torrent = await whilePlanning(
        queuePick(planner, pick, cancel: cancel),
        cancel,
      );
      if (torrent != null) queued.add(pick.item);
    } catch (error) {
      if (cancel.isCancelled) continue;
      _log.info('Could not queue ${pick.item}: $error');
      failed[pick.item] = error;
    } finally {
      // A later request for the same item is not this one's to end.
      if (ref.mounted && !cancel.isCancelled) pending.end(pick.item.id);
    }
  }
  if (failed.length == 1 && picks.length == 1) throw failed.values.first;
  if (failed.isNotEmpty) {
    throw SeasonDownloadException(
      failed,
      picks.length,
      movies: picks.every((p) => !p.item.isEpisode),
    );
  }
  return queued;
}
