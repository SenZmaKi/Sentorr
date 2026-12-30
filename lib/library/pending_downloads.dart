import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../player/models.dart';

/// How far a download asked for one by one is, before the queue has it.
enum PendingStage {
  /// Its torrent is searched, or waits for the viewer to agree to it.
  finding,

  /// Its torrent is known; its details are fetched and a file chosen.
  preparing,
}

/// A movie or episode the viewer asked to download that is not queued yet.
class PendingDownload {
  const PendingDownload(this.item, this.stage, {required this.cancel});
  final PlaybackItem item;
  final PendingStage stage;
  final VoidCallback cancel;
}

/// The viewer's downloads on their way to the queue, by item id. A season's
/// episodes are listed under the season instead.
final pendingDownloadsProvider =
    NotifierProvider<PendingDownloads, Map<String, PendingDownload>>(
      PendingDownloads.new,
    );

class PendingDownloads extends Notifier<Map<String, PendingDownload>> {
  @override
  Map<String, PendingDownload> build() => const {};

  void set(PendingDownload pending) =>
      state = {...state, pending.item.id: pending};

  void end(String id) {
    if (state.containsKey(id)) state = {...state}..remove(id);
  }

  /// Cancels those of [seriesId]'s [season], which is being cancelled.
  void cancelSeason(String seriesId, int season) {
    for (final pending in state.values.toList()) {
      final item = pending.item;
      if (item.series?.id == seriesId && item.season == season) {
        pending.cancel();
      }
    }
  }
}
