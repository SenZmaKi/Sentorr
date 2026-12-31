import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../collections/next.dart';
import '../following/notifier.dart';
import '../imdb/models.dart';
import '../player/models.dart';
import '../titles/pick_up.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';
import 'watch_activity.dart';

/// Keeps known resume cards visible while individual series resolve.
class ContinueRow {
  const ContinueRow(
    this.title, {
    required this.at,
    this.entry,
    this.error,
    this.collection,
  });
  final ImdbTitle title;
  final DateTime at;
  final WatchEntry? entry;
  final Object? error;

  /// Set for a movie not started yet: the collection it is next in.
  final String? collection;
}

/// [item] as its card shows it: from where it was left, as playing it
/// resumes there, else from the start.
WatchEntry _entryFor(Ref ref, PlaybackItem item, DateTime at) {
  final saved = ref.watch(
    watchHistoryProvider.select(
      (all) => all.where((e) => e.id == item.id).firstOrNull,
    ),
  );
  return saved != null && !saved.finished
      ? saved
      : WatchEntry.of(
          item,
          position: Duration.zero,
          duration: item.runtime ?? Duration.zero,
          at: at,
        );
}

final continueRowsProvider = Provider<List<ContinueRow>>((ref) {
  final known =
      ref.watch(continueWatchingProvider).value ?? const <WatchEntry>[];
  final rows = {
    for (final entry in known)
      entry.key: ContinueRow(
        entry.series ?? entry.title,
        at: entry.updatedAt,
        entry: entry,
      ),
  };
  // Paused, dropped and planned series stay off the shelf too, not only
  // their resume entries.
  final hidden = ref.watch(continueHiddenProvider);
  for (final followed in ref.watch(followedSeriesProvider)) {
    if (followed.manual ||
        hidden.contains(followed.id) ||
        rows.containsKey(followed.id)) {
      continue;
    }
    final pick = ref.watch(pickUpProvider(followed.id));
    if (pick.isLoading && !pick.hasValue) {
      rows[followed.id] = ContinueRow(followed.series, at: followed.watchedAt);
    } else if (pick.hasError && !pick.hasValue) {
      rows[followed.id] = ContinueRow(
        followed.series,
        at: followed.watchedAt,
        error: pick.error,
      );
    } else if (pick.value case PickUp(:final item?, :final entry)) {
      rows[followed.id] = ContinueRow(
        followed.series,
        // A rewatch is more recent than the furthest episode ever seen.
        at: entry?.updatedAt ?? followed.watchedAt,
        entry: _entryFor(ref, item, followed.watchedAt),
      );
    }
  }
  // Films decide for themselves what is set aside: planning one is no
  // reason to stop offering it.
  final takenOff = ref.watch(takenOffShelfProvider);
  for (final film in ref.watch(nextInCollectionsProvider).value ?? const []) {
    if (rows.containsKey(film.title.id) || takenOff.contains(film.title.id)) {
      continue;
    }
    rows[film.title.id] = ContinueRow(
      film.title,
      at: film.at,
      collection: film.collection,
      entry: WatchEntry.of(
        PlaybackItem(title: film.title),
        position: Duration.zero,
        duration: Duration(seconds: film.title.runtimeSeconds ?? 0),
        at: film.at,
      ),
    );
  }
  return rows.values.toList()..sort((a, b) => b.at.compareTo(a.at));
});
