import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../imdb/models.dart';
import '../lists/models.dart';
import '../lists/notifier.dart';
import '../shared/net/online.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';
import 'models.dart';
import 'providers.dart';

final _log = Logger('sentorr.collections.next');

/// The film to carry on with after one the viewer finished at [at].
typedef NextFilm = ({ImdbTitle title, String collection, DateTime at});

/// How long after finishing a film its collection is still being watched,
/// and how many finished films are looked at.
const _recent = Duration(days: 60), _maxFinished = 10;

/// The next film of each collection the viewer is partway through, latest
/// first: what the next episode is to a series.
final nextInCollectionsProvider = FutureProvider<List<NextFilm>>((ref) async {
  final known = ref.watch(collectionsProvider);
  if (known == null) return const [];
  // Looked up again once back online.
  ref.watch(onlineProvider);
  final lists = ref.watch(watchListsProvider);
  final removed = ref.watch(removedListTitlesProvider);
  // Progress changes every few seconds while watching; only a movie being
  // started or finished changes what is next.
  ref.watch(
    watchHistoryProvider.select(
      (all) => [
        for (final e in all)
          if (!e.isEpisode) '${e.id}:${e.finished}',
      ].join(' '),
    ),
  );
  final history = ref.read(watchHistoryProvider);
  final since = DateTime.now().subtract(_recent);
  final finished = [
    for (final e in history)
      if (!e.isEpisode && e.finished && e.updatedAt.isAfter(since)) e,
  ].take(_maxFinished).toList();
  final collections = await Future.wait([
    for (final e in finished)
      known.of(e.id).catchError((Object error) {
        _log.info('No next film after ${e.id}: $error');
        return null;
      }),
  ]);
  final next = <int, NextFilm?>{};
  for (final (i, collection) in collections.indexed) {
    if (collection == null || next.containsKey(collection.id)) continue;
    final title = nextFilm(
      collection,
      finished[i].id,
      history: history,
      lists: lists,
      removed: removed,
    );
    next[collection.id] = title == null
        ? null
        : (
            title: title,
            collection: collection.name,
            at: finished[i].updatedAt,
          );
  }
  return next.values.nonNulls.toList();
});

/// The first released film after [finishedId] the viewer has not seen. Null
/// when there is none, or they started it or set it aside.
ImdbTitle? nextFilm(
  MovieCollection collection,
  String finishedId, {
  required List<WatchEntry> history,
  required List<ListEntry> lists,
  required Set<String> removed,
}) {
  final status = {for (final e in lists) e.id: e.status};
  final played = {for (final e in history) e.id: e.finished};
  for (final t in collection.after(finishedId)) {
    if (removed.contains(t.id)) return null;
    switch (status[t.id]) {
      case WatchStatus.completed || WatchStatus.rewatching:
        continue;
      case WatchStatus.dropped || WatchStatus.paused:
        return null;
      case WatchStatus.planned || WatchStatus.watching || null:
        break;
    }
    return switch (played[t.id]) {
      null => t,
      false => null,
      true => nextFilm(
        collection,
        t.id,
        history: history,
        lists: lists,
        removed: removed,
      ),
    };
  }
  return null;
}
