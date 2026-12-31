import '../watching/models.dart';
import 'models.dart';

/// Each series in [entries] watched up to its furthest episode: what older
/// versions, which kept only the history, count as watched.
List<FollowedSeries> followedFromHistory(List<WatchEntry> entries) {
  final found = <String, WatchEntry>{};
  for (final e in entries) {
    final at = FollowedSeries.numberOf(e.item);
    if (at == null) continue;
    final known = found[e.key];
    if (known == null ||
        compareEpisodes(at, FollowedSeries.numberOf(known.item)!) > 0) {
      found[e.key] = e;
    }
  }
  return [
    for (final e in found.values)
      FollowedSeries.upTo(
        e.series!,
        FollowedSeries.numberOf(e.item)!,
        progress: e.progress,
        watchedAt: e.updatedAt,
        revision: e.revision,
      ),
  ]..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
}

/// [series] with what [history] shows was watched restored to those only
/// followed. A record already saying what was watched is left alone.
///
/// Older versions stored the baseline of a followed series as the furthest
/// episode watched, so real viewing before it was never recorded. There,
/// everything up to the furthest episode in the history counts, as in any
/// record of theirs. Later ones hold marks, so exactly the episodes in the
/// history are restored, e.g. once a series that was removed is followed
/// again.
List<FollowedSeries> recoverWatched(
  List<FollowedSeries> series,
  List<WatchEntry> history,
) {
  if (history.isEmpty || !series.any((s) => s.manual)) return series;
  final played = <String, List<WatchEntry>>{};
  for (final e in history) {
    if (FollowedSeries.numberOf(e.item) case final n? when n.season > 0) {
      (played[e.key] ??= []).add(e);
    }
  }
  return [
    for (final s in series)
      if (played[s.id] case final entries? when s.manual)
        s.before == null ? _marked(s, entries) : _upTo(s, entries)
      else
        s,
  ];
}

// Both keep the record's revision, so that every device recovers the same
// record and a removal treats it as before.

FollowedSeries _upTo(FollowedSeries s, List<WatchEntry> entries) {
  final found = followedFromHistory(entries).single.before!;
  return s.copyWith(
    before: WatchedBefore(
      reached: found.reached,
      progress: found.progress,
      revision: s.revision,
      at: found.at,
      seasons: s.before!.seasons,
    ),
    watchedAt: _later(s.watchedAt, found.at),
    versions: const [],
  );
}

FollowedSeries _marked(FollowedSeries s, List<WatchEntry> entries) {
  var marks = s.marks;
  for (final e in entries) {
    if (e.progress < WatchPlace.finishedFraction ||
        marks.watched(e.id, season: e.season) != null) {
      continue;
    }
    marks = marks.mark(
      [refOf(e.item)],
      watched: true,
      revision: s.revision,
      now: e.updatedAt,
    );
  }
  // The history is newest first.
  final last = entries.first;
  return s.copyWith(
    marks: marks.at(
      WatchPlace(
        FollowedSeries.numberOf(last.item)!,
        last.progress,
        revision: s.revision,
        at: last.updatedAt,
      ),
    ),
    watchedAt: _later(s.watchedAt, last.updatedAt),
    versions: const [],
  );
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
