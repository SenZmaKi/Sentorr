import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../imdb/models.dart';

final _log = Logger('sentorr.titles.paged');

/// What has been fetched so far of a listing IMDb hands out in pages.
class Paged<T> {
  const Paged(
    this.items, {
    this.nextCursor,
    this.total,
    this.loadingMore = false,
    this.error,
  });

  Paged.of(ImdbPage<T> page)
    : this(page.items, nextCursor: page.nextCursor, total: page.total);

  final List<T> items;
  final String? nextCursor;

  /// All there are, when IMDb says.
  final int? total;
  final bool loadingMore;

  /// Why the latest further page could not be fetched.
  final Object? error;

  bool get hasMore => nextCursor != null;

  /// "20 of 422" while more remain, "20+" when their number is unknown.
  String get countLabel => !hasMore
      ? '${items.length}'
      : total != null && total! > items.length
      ? '${items.length} of $total'
      : '${items.length}+';
}

/// Further pages for a notifier that holds a [Paged].
mixin Paging<T> {
  Ref get ref;

  Paged<T>? get paged;
  set paged(Paged<T> value);

  Future<ImdbPage<T>> fetch(String? cursor, CancelToken cancel);

  /// Fetches the next page, or the one that failed again.
  Future<void> loadMore() async {
    final before = paged;
    if (before == null || !before.hasMore || before.loadingMore) return;
    final cancel = CancelToken();
    ref.onDispose(cancel.cancel);
    paged = Paged(
      before.items,
      nextCursor: before.nextCursor,
      total: before.total,
      loadingMore: true,
    );
    // Rebuilt from its first page meanwhile, this page no longer follows.
    bool current() =>
        ref.mounted && !cancel.isCancelled && paged?.loadingMore == true;
    try {
      final page = await fetch(before.nextCursor, cancel);
      if (!current()) return;
      paged = Paged(
        [...before.items, ...page.items],
        nextCursor: page.nextCursor,
        total: page.total ?? before.total,
      );
    } catch (error) {
      if (!current()) return;
      _log.info('$runtimeType could not load its next page: $error');
      paged = Paged(
        before.items,
        nextCursor: before.nextCursor,
        total: before.total,
        error: error,
      );
    }
  }
}
