import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../collections/models.dart';
import '../collections/providers.dart';
import '../collections/watched.dart';
import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../imdb/models.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../sync/elsewhere.dart';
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
/// one collection count together, shown as the one to watch next.
typedef OfflinePick = ({ImdbTitle show, LibraryEntry next, int count});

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
  final history = {for (final w in ref.watch(watchHistoryProvider)) w.key: w};
  return [
    for (final MapEntry(key: id, value: entries) in byShow.entries.take(5))
      if (entries.first.item.series case final series?)
        (show: series, next: _next(entries, history[id]), count: entries.length)
      else if (_nextFilm(
            entries,
            places,
            (id) => ref.watch(movieSeenProvider(id)),
          )
          case final next)
        (show: next.item.title, next: next, count: entries.length),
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

/// The episode being watched if it is here, else the first downloaded one
/// after it, else the first downloaded.
LibraryEntry _next(List<LibraryEntry> entries, WatchEntry? watched) {
  if (entries.length == 1 || watched == null) {
    return entries.reduce((a, b) => _order(a) <= _order(b) ? a : b);
  }
  final sorted = [...entries]..sort((a, b) => _order(a) - _order(b));
  final at = (watched.season ?? 0) * 10000 + (watched.episode ?? 0);
  return sorted.firstWhere(
    (e) => watched.finished ? _order(e) > at : _order(e) >= at,
    orElse: () => sorted.first,
  );
}

int _order(LibraryEntry e) =>
    (e.item.season ?? 0) * 10000 + (e.item.episode ?? 0);
