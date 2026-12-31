import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../collections/models.dart';
import '../collections/providers.dart';
import '../collections/watched.dart';
import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../imdb/models.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../sync/elsewhere.dart';
import '../titles/pick_up.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';

/// Finished downloads, newest first: what still plays offline.
final finishedDownloadsProvider = Provider<List<LibraryEntry>>((ref) {
  final downloads = {
    for (final d in ref.watch(downloadsProvider).value ?? <DownloadItem>[])
      d.id: d,
  };
  return [
    for (final e in ref.watch(libraryProvider))
      if (offlineStateOf(e, downloads[e.downloadId]) is Downloaded) e,
  ]..sort((a, b) => b.addedAt.compareTo(a.addedAt));
});

/// Whether movie or episode [id] plays without the internet: downloaded
/// here, or finished on a paired device in reach.
final playableOfflineProvider = Provider.family<bool, String>(
  (ref, id) =>
      ref.watch(finishedDownloadsProvider).any((e) => e.item.id == id) ||
      ref.watch(elsewhereOfProvider(id))?.finished == true,
);

/// A downloaded movie or series, and the file Play starts for it. Films of
/// one collection count together, shown as the one to watch next. [replay]
/// when everything downloaded of it was seen.
typedef OfflinePick = ({
  ImdbTitle show,
  LibraryEntry next,
  int count,
  bool replay,
});

/// The offline spotlight: up to five downloaded movies and series, most
/// recently downloaded first.
final offlineSpotlightProvider = Provider<List<OfflinePick>>((ref) {
  final byShow = <String, List<LibraryEntry>>{};
  final places = ref.watch(collectionPlacesProvider);
  for (final e in ref.watch(finishedDownloadsProvider)) {
    final show = switch (places[e.id]) {
      final place? => 'collection:${place.id}',
      null => (e.item.series ?? e.item.title).id,
    };
    byShow.putIfAbsent(show, () => []).add(e);
  }
  // Where Continue watching picks each series up.
  final partway = {for (final w in ref.watch(inProgressProvider)) w.key: w};
  final followed = {for (final s in ref.watch(followedSeriesProvider)) s.id: s};
  return [
    for (final MapEntry(key: id, value: entries) in byShow.entries.take(5))
      if (entries.first.item.series case final series?)
        _nextEpisode(series, entries, partway[id], followed[id])
      else if (_nextFilm(
            entries,
            places,
            (id) => ref.watch(movieSeenProvider(id)),
          )
          case final next)
        (
          show: next.item.title,
          next: next,
          count: entries.length,
          replay: false,
        ),
  ];
});

/// The first film in release order not [seen] yet, else the first.
LibraryEntry _nextFilm(
  List<LibraryEntry> films,
  Map<String, CollectionPlace> places,
  bool Function(String id) seen,
) {
  if (films.length == 1) return films.single;
  final sorted = [...films]
    ..sort((a, b) => CollectionPlace.compare(places[a.id]!, places[b.id]!));
  return sorted.firstWhere((e) => !seen(e.id), orElse: () => sorted.first);
}

/// The episode left partway if it is here, else the first downloaded one
/// that comes next, else any not watched, else the first as a replay.
OfflinePick _nextEpisode(
  ImdbTitle series,
  List<LibraryEntry> entries,
  WatchEntry? partway,
  FollowedSeries? followed,
) {
  final sorted = [...entries]
    ..sort((a, b) => compareEpisodes(_number(a), _number(b)));
  final resume = localPickUp(partway, followed)?.item;
  final place = followed?.place;
  bool unwatched(LibraryEntry e) =>
      followed == null || !followed.watchedItem(e.item);
  bool ahead(LibraryEntry e) {
    if (place == null) return unwatched(e);
    final order = compareEpisodes(_number(e), place.number);
    return order == 0
        ? !place.finished
        : order > 0 && (place.again || unwatched(e));
  }

  final next =
      sorted.where((e) => e.id == resume?.id).firstOrNull ??
      sorted.where(ahead).firstOrNull ??
      sorted.where(unwatched).firstOrNull;
  return (
    show: series,
    next: next ?? sorted.first,
    count: entries.length,
    replay: next == null,
  );
}

EpisodeNumber _number(LibraryEntry e) =>
    (season: e.item.season ?? 0, episode: e.item.episode ?? 0);

/// Finished movies and episodes on paired devices in reach that are not
/// downloaded here: what else plays without the internet.
final nearbyDownloadsProvider = Provider<List<Elsewhere>>((ref) {
  final seen = {for (final e in ref.watch(finishedDownloadsProvider)) e.id};
  return [
    for (final device in ref.watch(elsewhereProvider))
      for (final e in device.items)
        if (e.finished && seen.add(e.item.id)) e,
  ];
});
