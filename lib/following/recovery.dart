import '../watching/models.dart';
import 'models.dart';

/// [series] with progress restored to those only followed that [history]
/// shows were watched. Following used to store its baseline as the furthest
/// episode watched, so real viewing before it was never recorded. Only the
/// watch history, which holds nothing but real playback, is trusted here: a
/// record already saying what was watched is left alone.
List<FollowedSeries> recoverWatched(
  List<FollowedSeries> series,
  List<WatchEntry> history,
) {
  if (!series.any((s) => s.manual)) return series;
  final watched = {
    for (final s in FollowedSeries.fromHistory(history)) s.id: s,
  };
  return [
    for (final s in series)
      if (watched[s.id] case final found? when s.manual)
        // The revision stays, so every device recovers the same record and
        // a removal treats it as before.
        s.copyWith(
          reached: found.reached,
          progress: found.progress,
          watchedAt: found.watchedAt.isAfter(s.watchedAt)
              ? found.watchedAt
              : s.watchedAt,
        )
      else
        s,
  ];
}
