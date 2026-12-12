import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../player/models.dart';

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
/// Dismissed ones stay out until the app restarts.
final autoDownloadReviewsProvider =
    NotifierProvider<AutoDownloadReviews, List<AutoDownloadReview>>(
      AutoDownloadReviews.new,
    );

class AutoDownloadReviews extends Notifier<List<AutoDownloadReview>> {
  final _dismissed = <String>{};

  @override
  List<AutoDownloadReview> build() => const [];

  bool skipped(String id) =>
      _dismissed.contains(id) || state.any((r) => r.item.id == id && !r.retry);

  /// Shows [review], replacing an earlier one for the same item.
  void add(AutoDownloadReview review) {
    final id = review.item.id;
    if (_dismissed.contains(id)) return;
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

  void dismiss(String id) {
    _dismissed.add(id);
    remove(id);
  }
}
