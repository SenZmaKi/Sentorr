import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../following/due_episodes.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../imdb/repository.dart';
import '../lists/models.dart';
import '../lists/notifier.dart';
import '../lists/series_standing.dart';
import '../player/models.dart';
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
  final f = followed!;
  final reached = f.reached;
  if (f.seasonWatches.values.any((watch) => watch.through != null)) {
    final standing = await standingOf(imdb, f);
    if (standing case UpNext(:final next)) {
      final from = f.copyWith(
        reached: (season: next.season, episode: next.episode - 1),
        progress: 1,
      );
      final item = (await dueEpisodes(imdb, from, limit: 1)).firstOrNull;
      return PickUp(item: item, season: item?.season ?? next.season);
    }
  }
  // Without a saved position, an unseen furthest episode plays again from
  // its start; a seen one gives way to the episode after it.
  final from = f.seen(reached)
      ? f
      : f.copyWith(
          reached: (season: reached.season, episode: reached.episode - 1),
        );
  final next = (await dueEpisodes(imdb, from, limit: 1)).firstOrNull;
  return PickUp(item: next, season: next?.season ?? reached.season);
}

/// [pickUpFor] the title [id] from the viewer's history and follows.
final pickUpProvider = FutureProvider.autoDispose.family<PickUp?, String>((
  ref,
  id,
) {
  // One subscription for everything the lists decide; see below.
  final lists = ref.read(watchListsProvider.notifier);
  final (:removed, :rewatching) = ref.watch(
    watchListsProvider.select((_) => _listed(lists, id)),
  );
  if (removed) return null;
  // Select from source notifiers directly. Selecting through derived history
  // or follow providers can notify another paused branch while TickerMode
  // resumes the covered shell during build (Riverpod 3.4.3).
  final entry = ref.watch(
    watchHistoryProvider.select((all) => _entryOf(all, id, rewatching)),
  );
  final watched = ref.watch(
    followedSeriesProvider.select(
      (all) => all.where((s) => s.id == id).firstOrNull,
    ),
  );
  final followed = rewatching == null ? watched : _rewatch(entry);
  final local = localPickUp(entry, followed);
  if (local?.pending != true) return local;
  final key = nextEpisodeKey(
    id,
    followed!.reached.season,
    followed.reached.episode,
  );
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
  if (!followed.seasonWatches.values.any((watch) => watch.through != null) &&
      followed.seen(followed.reached) &&
      saved.known &&
      (saved.next != null || hasEnded(followed.series))) {
    final next = saved.next;
    return PickUp(
      item: next?.item,
      season: next?.season ?? followed.reached.season,
    );
  }
  return pickUpFor(
    ref.watch(imdbRepositoryProvider),
    entry: entry,
    followed: followed,
  );
});

/// Whether [id] was taken off the lists, and since when it is rewatched.
({bool removed, DateTime? rewatching}) _listed(
  WatchListsNotifier lists,
  String id,
) {
  final entry = lists.snapshot.entries.where((e) => e.id == id).firstOrNull;
  return (
    removed: entry?.removed ?? false,
    rewatching:
        entry?.status == WatchStatus.rewatching &&
            entry!.title.canHaveEpisodes == true
        ? entry.updatedAt
        : null,
  );
}

/// The entry of [id] to carry on from. A rewatch goes by what was last
/// played since it began: the furthest episode ever seen is long past it.
WatchEntry? _entryOf(List<WatchEntry> all, String id, DateTime? rewatching) {
  if (rewatching == null) {
    return inProgressEntries(all).where((e) => e.key == id).firstOrNull;
  }
  return all
      .where((e) => e.key == id && !e.updatedAt.isBefore(rewatching))
      .fold(
        null,
        (last, e) =>
            last == null || e.updatedAt.isAfter(last.updatedAt) ? e : last,
      );
}

/// A rewatch's own place in its series, as though nothing after [last] was
/// ever seen; null before any of it was played.
FollowedSeries? _rewatch(WatchEntry? last) {
  final at = last == null ? null : FollowedSeries.numberOf(last.item);
  return at == null
      ? null
      : FollowedSeries(
          series: last!.series!,
          reached: at,
          progress: last.progress,
          watchedAt: last.updatedAt,
        );
}

/// Whether [entry]'s episode was marked watched since it was left partway.
bool _doneWith(WatchEntry entry, FollowedSeries followed) {
  final at = FollowedSeries.numberOf(entry.item);
  return at != null &&
      followed.seen(at) &&
      !entry.updatedAt.isAfter(followed.watchedAt);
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
  if (ref.watch(
    watchListsProvider.select((_) => _listed(lists, entry.key).removed),
  )) {
    return null;
  }
  final followed = ref.watch(
    followedSeriesProvider.select(
      (all) => all.where((s) => s.id == entry.key).firstOrNull,
    ),
  );
  return followed != null && !followed.manual && _doneWith(entry, followed)
      ? null
      : entry;
});

/// Resume information needs no metadata request.
PickUp? localPickUp(WatchEntry? entry, FollowedSeries? followed) {
  PickUp resume(WatchEntry e) =>
      PickUp(item: e.item, entry: e, season: e.season);
  if (followed == null || followed.manual) {
    return entry == null ? null : resume(entry);
  }
  if (entry != null) {
    final at = FollowedSeries.numberOf(entry.item);
    if (!_doneWith(entry, followed) &&
        (at == null || compareEpisodes(at, followed.reached) >= 0)) {
      return resume(entry);
    }
  }
  return PickUp(season: followed.reached.season, pending: true);
}

/// Show known viewing intent immediately while metadata resolves.
final pickUpPresentationProvider = Provider.autoDispose.family<PickUp?, String>((
  ref,
  id,
) {
  // Subscribe through pickup only. Watching its inputs here as well creates
  // a diamond that Riverpod 3.4.3 can flush while TickerMode resumes in build.
  final resolved = ref.watch(pickUpProvider(id));
  final (:removed, :rewatching) = _listed(
    ref.read(watchListsProvider.notifier),
    id,
  );
  if (removed) return null;
  final entry = _entryOf(ref.read(watchHistoryProvider), id, rewatching);
  final local = localPickUp(
    entry,
    rewatching == null ? ref.read(followedProvider(id)) : _rewatch(entry),
  );
  // Saved viewing state is authoritative even while the async provider
  // still carries an empty result from before this title was started.
  if (local?.pending != true) return local;
  if (!resolved.isLoading && resolved.value != null) return resolved.value;
  return local;
});
