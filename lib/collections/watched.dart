import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../imdb/models.dart';
import '../lists/models.dart';
import '../lists/notifier.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';
import 'models.dart';

/// Whether the viewer has seen movie [id]: completed, or played to its end
/// and not taken off their lists since.
final movieSeenProvider = Provider.autoDispose.family<bool, String>((ref, id) {
  final status = ref.watch(watchStatusProvider(id));
  if (status != null) {
    return status == WatchStatus.completed || status == WatchStatus.rewatching;
  }
  return !ref.watch(
        removedListTitlesProvider.select((removed) => removed.contains(id)),
      ) &&
      ref.watch(
        watchHistoryProvider.select(
          (all) => all.any((e) => e.id == id && e.finished),
        ),
      );
});

/// Every released movie of [collection] seen.
bool collectionSeen(WidgetRef ref, MovieCollection collection) =>
    collection.released.isNotEmpty &&
    collection.released
        .map((id) => ref.watch(movieSeenProvider(id)))
        .toList()
        .every((seen) => seen);

/// Moves a collection's movies between lists together.
extension CollectionLists on WatchListsNotifier {
  /// Marks every released movie seen, for what the viewer saw elsewhere.
  Future<void> completeCollection(MovieCollection collection) async {
    for (final t in collection.out) {
      if (statusOf(t.id) != WatchStatus.rewatching) {
        await set(t, WatchStatus.completed);
      }
    }
  }

  /// Takes the movies seen off the lists, so none counts as seen.
  /// [history] says which were seen without being listed.
  Future<void> uncompleteCollection(
    MovieCollection collection,
    List<WatchEntry> history,
  ) async {
    final finished = {
      for (final e in history)
        if (e.finished) e.id,
    };
    for (final t in collection.titles) {
      switch (statusOf(t.id)) {
        case WatchStatus.completed || WatchStatus.rewatching:
          await set(t, null);
        case null when finished.contains(t.id):
          // Seen by its history alone: only a removal overrules that, and
          // only what was listed can be removed.
          await set(t, WatchStatus.completed);
          await set(t, null);
        case _:
      }
    }
  }

  /// Plans [titles], those already on a list left where they are.
  Future<void> plan(Iterable<ImdbTitle> titles) async {
    for (final t in titles) {
      if (statusOf(t.id) == null) await set(t, WatchStatus.planned);
    }
  }
}
