import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../imdb/providers.dart';
import 'paged.dart';

/// Everything a person worked on, newest first. The profile brings the
/// first page; the rest follow on their own, since counts, order and the
/// career strip mean little until they are all in.
final personCreditsProvider = NotifierProvider.autoDispose
    .family<PersonCreditsNotifier, Paged<ImdbFilmCredit>, String>(
      PersonCreditsNotifier.new,
    );

class PersonCreditsNotifier extends Notifier<Paged<ImdbFilmCredit>>
    with Paging<ImdbFilmCredit> {
  PersonCreditsNotifier(this.personId);

  final String personId;

  @override
  Paged<ImdbFilmCredit> build() {
    final d = ref.watch(personDetailsProvider(personId).select((d) => d.value));
    if (d == null) return const Paged([]);
    if (d.creditsCursor != null) Future.microtask(loadRest);
    return Paged(d.credits, nextCursor: d.creditsCursor, total: d.creditTotal);
  }

  /// Fetches every page left, stopping at one that fails.
  Future<void> loadRest() async {
    while (ref.mounted && state.hasMore && !state.loadingMore) {
      await loadMore();
      if (!ref.mounted || state.error != null) return;
    }
  }

  @override
  Paged<ImdbFilmCredit> get paged => state;

  @override
  set paged(Paged<ImdbFilmCredit> value) => state = Paged(
    ImdbFilmCredit.newestFirst(value.items),
    nextCursor: value.nextCursor,
    total: value.total,
    loadingMore: value.loadingMore,
    error: value.error,
  );

  @override
  Future<ImdbPage<ImdbFilmCredit>> fetch(String? cursor, CancelToken cancel) =>
      ref
          .read(imdbRepositoryProvider)
          .getPersonCredits(personId, cursor: cursor, cancelToken: cancel);
}

/// Photos of a person, from the page their profile brings on.
final personPhotosProvider = NotifierProvider.autoDispose
    .family<PersonPhotosNotifier, Paged<ImdbImage>, String>(
      PersonPhotosNotifier.new,
    );

class PersonPhotosNotifier extends Notifier<Paged<ImdbImage>>
    with Paging<ImdbImage> {
  PersonPhotosNotifier(this.personId);

  final String personId;

  @override
  Paged<ImdbImage> build() {
    final d = ref.watch(personDetailsProvider(personId).select((d) => d.value));
    return d == null
        ? const Paged([])
        : Paged(d.images, nextCursor: d.imagesCursor, total: d.imageTotal);
  }

  @override
  Paged<ImdbImage> get paged => state;

  @override
  set paged(Paged<ImdbImage> value) => state = value;

  @override
  Future<ImdbPage<ImdbImage>> fetch(String? cursor, CancelToken cancel) => ref
      .read(imdbRepositoryProvider)
      .getPersonImages(personId, cursor: cursor, cancelToken: cancel);
}

/// A person's part in one series; [categories] as IMDb ids, comma-joined
/// so that equal keys are equal.
typedef CreditedEpisodesKey = ({
  String personId,
  String seriesId,
  String categories,
});

/// The episodes a person appears in or worked on, newest first.
final creditedEpisodesProvider = FutureProvider.autoDispose
    .family<ImdbPage<ImdbEpisode>, CreditedEpisodesKey>((ref, key) {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(imdbRepositoryProvider)
          .getPersonEpisodes(
            key.personId,
            key.seriesId,
            key.categories.split(','),
            cancelToken: cancel,
          );
    });
