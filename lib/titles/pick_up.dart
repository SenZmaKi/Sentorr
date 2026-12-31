import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../following/due_episodes.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../imdb/repository.dart';
import '../lists/notifier.dart';
import '../lists/series_standing.dart';
import '../player/models.dart';
import '../shared/state_clock.dart';
import '../watching/models.dart';
import '../watching/next_episode.dart';
import '../watching/notifier.dart';

/// Where the viewer carries on with a movie or series they have started.
class PickUp {
  const PickUp({
    required this.season,
    this.item,
    this.entry,
    this.pending = false,
  });

  /// What plays next; null when a series is caught up.
  final PlaybackItem? item;

  /// How far into [item] the viewer is, when it was left partway; the
  /// player picks up where it stopped.
  final WatchEntry? entry;
  bool get resume => entry != null;

  /// Local history is known; the next aired episode is still resolving.
  final bool pending;

  /// A successful lookup found no remaining aired episode.
  bool get caughtUp => !pending && item == null;

  /// The season the viewer is in; null for a movie.
  final int? season;
}

/// Where the viewer would carry on with [id]: the episode or movie they
/// left partway, else a series' next episode. Null for a title not
/// started, or a series only followed from its page.
Future<PickUp?> pickUpFor(
  ImdbRepository imdb, {
  WatchEntry? entry,
  FollowedSeries? followed,
}) async {
  final local = localPickUp(entry, followed);
  if (local?.pending != true) return local;
  final next = (await dueEpisodes(imdb, followed!, limit: 1)).firstOrNull;
  return PickUp(
    item: next,
    season: next?.season ?? followed.place!.number.season,
  );
}

/// [pickUpFor] the title [id] from the viewer's history and follows.
final pickUpProvider = FutureProvider.autoDispose.family<PickUp?, String>((
  ref,
  id,
) {
  // Select from source notifiers directly. Selecting through derived history
  // or follow providers can notify another paused branch while TickerMode
  // resumes the covered shell during build (Riverpod 3.4.3).
  final lists = ref.read(watchListsProvider.notifier);
  if (ref.watch(watchListsProvider.select((_) => _removed(lists, id)))) {
    return null;
  }
  final entry = ref.watch(
    watchHistoryProvider.select(
      (all) => inProgressEntries(all).where((e) => e.key == id).firstOrNull,
    ),
  );
  final followed = ref.watch(
    followedSeriesProvider.select(
      (all) => all.where((s) => s.id == id).firstOrNull,
    ),
  );
  final local = localPickUp(entry, followed);
  if (local?.pending != true) return local;
  final place = followed!.place!;
  final key = nextEpisodeKey(id, place.number.season, place.number.episode);
  // History saves rebuild the cache map, including progress for unrelated
  // titles. Only this key's presence/value can change this pickup; presence
  // matters because a stored null means confirmed caught up.
  final saved = ref.watch(
    savedNextEpisodesProvider.select(
      (entries) => (known: entries.containsKey(key), next: entries[key]),
    ),
  );
  // A saved episode stands; a saved "caught up" stands only for a series
  // that has ended, since a running one airs new episodes after it.
  if (saved.next case final next? when comesNext(followed, next)) {
    return PickUp(item: next.item, season: next.season);
  }
  if (place.finished &&
      saved.known &&
      saved.next == null &&
      hasEnded(followed.series)) {
    return PickUp(season: place.number.season);
  }
  return pickUpFor(
    ref.watch(imdbRepositoryProvider),
    entry: entry,
    followed: followed,
  );
});

/// Whether [id] was taken off the lists.
bool _removed(WatchListsNotifier lists, String id) =>
    lists.snapshot.entries.where((e) => e.id == id).firstOrNull?.removed ??
    false;

/// Whether [entry]'s episode was marked watched since it was left partway.
bool _doneWith(WatchEntry entry, FollowedSeries followed) {
  if (!followed.watchedItem(entry.item)) return false;
  final mark = followed.marks.episodes[entry.id], before = followed.before;
  final (revision, at) = mark != null
      ? (mark.revision, mark.at)
      : (before!.revision, before.at);
  return compareRevision(entry.revision, entry.updatedAt, revision, at) <= 0;
}

/// Where the viewer left item [id] partway; null when they never started
/// it, finished it, marked it watched since, or took its title off their
/// lists, after which it plays from the start.
final partlyWatchedProvider = Provider.autoDispose.family<WatchEntry?, String>((
  ref,
  id,
) {
  final entry = ref.watch(
    watchHistoryProvider.select(
      (all) => all.where((e) => e.id == id).firstOrNull,
    ),
  );
  if (entry == null ||
      entry.position <= Duration.zero ||
      (entry.series == null
          ? entry.finished
          : entry.progress >= FollowedSeries.caughtUpFraction)) {
    return null;
  }
  final lists = ref.read(watchListsProvider.notifier);
  if (ref.watch(watchListsProvider.select((_) => _removed(lists, entry.key)))) {
    return null;
  }
  final followed = ref.watch(
    followedSeriesProvider.select(
      (all) => all.where((s) => s.id == entry.key).firstOrNull,
    ),
  );
  return followed != null && _doneWith(entry, followed) ? null : entry;
});

/// Resume information needs no metadata request.
PickUp? localPickUp(WatchEntry? entry, FollowedSeries? followed) {
  final place = followed?.place;
  if (entry != null && _resumes(entry, followed, place)) {
    return PickUp(item: entry.item, entry: entry, season: entry.season);
  }
  return place == null
      ? null
      : PickUp(season: place.number.season, pending: true);
}

/// Whether [entry], left partway, is what the viewer watched last.
bool _resumes(WatchEntry entry, FollowedSeries? followed, WatchPlace? place) {
  if (place == null) return true;
  final later =
      compareRevision(
        entry.revision,
        entry.updatedAt,
        place.revision,
        place.at,
      ) >
      0;
  // Marked watched since, it needs no finishing.
  return FollowedSeries.numberOf(entry.item) == place.number
      ? !place.finished || later
      // A special, or an episode from a history restored on its own.
      : later && !followed!.watchedItem(entry.item);
}

/// Show known viewing intent immediately while metadata resolves.
final pickUpPresentationProvider = Provider.autoDispose.family<PickUp?, String>((
  ref,
  id,
) {
  // Subscribe through pickup only. Watching its inputs here as well creates
  // a diamond that Riverpod 3.4.3 can flush while TickerMode resumes in build.
  final resolved = ref.watch(pickUpProvider(id));
  if (_removed(ref.read(watchListsProvider.notifier), id)) return null;
  final local = localPickUp(
    ref.read(inProgressProvider).where((e) => e.key == id).firstOrNull,
    ref.read(followedProvider(id)),
  );
  // Saved viewing state is authoritative even while the async provider
  // still carries an empty result from before this title was started.
  if (local?.pending != true) return local;
  if (!resolved.isLoading && resolved.value != null) return resolved.value;
  return local;
});
