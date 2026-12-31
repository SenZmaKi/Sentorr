import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import 'paged.dart';

/// Whether a title's reviews that reveal the plot are shown. Off until the
/// viewer asks, for that title alone; holds for the session.
final showSpoilersProvider =
    NotifierProvider.family<ShowSpoilersNotifier, bool, String>(
      ShowSpoilersNotifier.new,
    );

class ShowSpoilersNotifier extends Notifier<bool> {
  ShowSpoilersNotifier(this.titleId);

  final String titleId;

  @override
  bool build() => false;

  void set(bool show) => state = show;
}

typedef ReviewsKey = ({String id, bool spoilers});

/// A title's reviews, best regarded first; [ReviewsKey.spoilers] includes
/// reviews that reveal the plot.
final titleReviewsProvider = AsyncNotifierProvider.autoDispose
    .family<ReviewsNotifier, Paged<ImdbReview>, ReviewsKey>(
      ReviewsNotifier.new,
    );

class ReviewsNotifier extends AsyncNotifier<Paged<ImdbReview>>
    with Paging<ImdbReview> {
  ReviewsNotifier(this.key);

  final ReviewsKey key;

  @override
  Future<Paged<ImdbReview>> build() async {
    final cancel = CancelToken();
    ref.onDispose(cancel.cancel);
    return Paged.of(await fetch(null, cancel));
  }

  @override
  Paged<ImdbReview>? get paged => state.value;

  @override
  set paged(Paged<ImdbReview> value) => state = AsyncData(value);

  @override
  Future<ImdbPage<ImdbReview>> fetch(String? cursor, CancelToken cancel) async {
    final page = await ref
        .read(imdbRepositoryProvider)
        .getReviews(
          key.id,
          limit: 12,
          cursor: cursor,
          hideSpoilers: !key.spoilers,
          cancelToken: cancel,
        );
    return ImdbPage(
      items: [
        for (final r in page.items)
          if ((r.content ?? '').isNotEmpty) r,
      ],
      nextCursor: page.nextCursor,
      total: page.total,
    );
  }
}
