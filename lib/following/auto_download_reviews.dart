import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/manager.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../player/models.dart';
import 'auto_download_skips.dart';

/// An episode auto-download skipped because no torrent matched exactly.
class AutoDownloadReview {
  const AutoDownloadReview(this.item, this.reason, {this.retry = false});
  final PlaybackItem item;
  final String reason;

  /// Tried again on each check, as when there was no room or the search
  /// failed; others wait for the viewer.
  final bool retry;
}

/// Episodes waiting for the viewer to pick a download, newest first.
/// Dismissed ones stay out until the viewer downloads them.
final autoDownloadReviewsProvider =
    NotifierProvider<AutoDownloadReviews, List<AutoDownloadReview>>(
      AutoDownloadReviews.new,
    );

class AutoDownloadReviews extends Notifier<List<AutoDownloadReview>> {
  @override
  List<AutoDownloadReview> build() {
    // Got some other way, e.g. from its title page: nothing left to choose.
    ref.listen(libraryProvider, (_, _) => _reconcile());
    ref.listen(copyingProvider.select((all) => all.keys.join(' ')), (_, _) {
      _reconcile();
    });
    ref.listen(downloadsProvider, (_, _) => _reconcile());
    return const [];
  }

  AutoDownloadSkips get _skips => ref.read(autoDownloadSkipsProvider);

  bool skipped(String id) =>
      _skips.contains(id) || state.any((r) => r.item.id == id && !r.retry);

  /// Shows [review], replacing an earlier one for the same item.
  void add(AutoDownloadReview review) {
    final id = review.item.id;
    if (_skips.contains(id) || _coming(id)) return;
    state = [
      review,
      for (final r in state)
        if (r.item.id != id) r,
    ];
  }

  void remove(String id) => state = [
    for (final r in state)
      if (r.item.id != id) r,
  ];

  /// Leaves [id] out of automatic downloads for good.
  void dismiss(String id) {
    unawaited(_skips.add(id));
    remove(id);
  }

  /// Whether [id] is here or on its way, and has not failed.
  bool _coming(String id) {
    if (ref.read(copyingProvider).containsKey(id)) return true;
    final library = ref.read(libraryProvider.notifier);
    final entry = library.entry(id);
    return entry != null && library.stateOf(entry) is! DownloadFailed;
  }

  void _reconcile() {
    if (state.isEmpty) return;
    final left = [
      for (final r in state)
        if (!_coming(r.item.id)) r,
    ];
    if (left.length != state.length) state = left;
  }
}
