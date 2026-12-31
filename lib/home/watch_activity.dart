import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../following/notifier.dart';
import '../lists/models.dart';
import '../lists/notifier.dart';
import '../titles/pick_up.dart';
import '../watching/next_episode.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';

/// Titles the viewer took off Continue watching and has not watched since.
final takenOffShelfProvider = Provider<Set<String>>((ref) {
  final entries = ref.watch(watchHistoryProvider);
  final hidden = ref.read(watchHistoryRepositoryProvider).hidden;
  if (hidden.isEmpty) return const {};
  final latest = <String, int>{};
  for (final e in entries) {
    if (e.revision > (latest[e.key] ?? 0)) latest[e.key] = e.revision;
  }
  for (final s in ref.watch(followedSeriesProvider)) {
    if (s.revision > (latest[s.id] ?? 0)) latest[s.id] = s.revision;
  }
  return {
    for (final MapEntry(:key, :value) in hidden.entries)
      if (value >= (latest[key] ?? 0)) key,
  };
});

/// Titles kept off Continue watching: taken off it, removed from the lists,
/// or set aside as paused, dropped or only planned.
final continueHiddenProvider = Provider<Set<String>>(
  (ref) => {
    ...ref.watch(takenOffShelfProvider),
    ...ref.watch(removedListTitlesProvider),
    for (final entry in ref.watch(watchListsProvider))
      if (entry.status == WatchStatus.paused ||
          entry.status == WatchStatus.dropped ||
          entry.status == WatchStatus.planned)
        entry.id,
  },
);

/// Paused movies/episodes and the next aired episode of started series.
/// Next metadata is persisted separately; it never counts as watched.
final continueWatchingProvider = Provider<AsyncValue<List<WatchEntry>>>((ref) {
  final hidden = ref.watch(continueHiddenProvider);
  final entries = {for (final e in ref.watch(inProgressProvider)) e.key: e};
  final rewatching = {
    for (final e in ref.watch(watchListsProvider))
      if (e.status == WatchStatus.rewatching) e.id,
  };
  for (final followed in ref.watch(followedSeriesProvider)) {
    if (followed.manual || hidden.contains(followed.id)) continue;
    final entry = entries.remove(followed.id);
    // Its own place is not the furthest episode's; see [pickUpProvider].
    if (rewatching.contains(followed.id)) continue;
    final local = localPickUp(entry, followed);
    if (local?.resume == true) {
      entries[followed.id] = entry!;
      continue;
    }
    final cached =
        ref.watch(savedNextEpisodesProvider)[nextEpisodeKey(
          followed.id,
          followed.reached.season,
          followed.reached.episode,
        )];
    // A season marked unwatched comes before the saved episode.
    final reset = followed.seasonWatches.values.any((w) => w.through != null);
    if (cached == null || reset || !followed.seen(followed.reached)) continue;
    entries[followed.id] = WatchEntry.of(
      cached.item,
      position: Duration.zero,
      duration: cached.duration,
      at: followed.watchedAt,
    );
  }
  return AsyncData(
    entries.values.where((entry) => !hidden.contains(entry.key)).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  );
});
