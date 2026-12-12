import '../imdb/models.dart';
import 'models.dart';
import 'season_watch.dart';

/// How marking episodes watched by hand changes a followed series' record.
/// Each returns null when nothing changes; [revision] is only taken then.

/// [series] seen up to [through], e.g. a season watched elsewhere. Never
/// moves an ordinary record back; one followed from its page takes
/// [through] as where the viewer really is.
FollowedSeries? markedWatched(
  FollowedSeries? known,
  ImdbTitle series,
  EpisodeNumber through,
  DateTime now,
  int Function() revision,
) {
  if (known != null && !known.manual && known.seen(through)) return null;
  if (known != null && known.seasonWatches[through.season]?.through != null) {
    final at = revision();
    return known
        .copyWith(
          watchedAt: now,
          revision: at,
          seasonWatches: {
            ...known.seasonWatches,
            through.season: SeasonWatch(null, at, now),
          },
        )
        .watched(through, 1, now, revision: at);
  }
  return known == null
      ? FollowedSeries(
          series: series,
          reached: through,
          progress: 1,
          watchedAt: now,
          revision: revision(),
        )
      : known.manual
      ? known.copyWith(
          reached: through,
          progress: 1,
          watchedAt: now,
          manual: false,
          revision: revision(),
        )
      : known.watched(through, 1, now, revision: revision());
}

/// The whole series seen, cancelling explicit season resets for sync.
FollowedSeries? markedAllWatched(
  FollowedSeries? known,
  ImdbTitle series,
  EpisodeNumber? through,
  DateTime now,
  int Function() revision,
) {
  if (through == null && known == null) return null;
  final at = revision();
  return (known ??
          FollowedSeries(
            series: series,
            reached: through!,
            progress: 1,
            watchedAt: now,
          ))
      .copyWith(
        reached:
            through == null ||
                (known != null &&
                    !known.manual &&
                    compareEpisodes(known.reached, through) > 0)
            ? null
            : through,
        progress: 1,
        manual: false,
        watchedAt: now,
        revision: at,
        seasonWatches: {
          if (known != null)
            for (final season in known.seasonWatches.keys)
              season: SeasonWatch(null, at, now),
        },
      );
}

/// Only [season] cleared, retaining the furthest episode and other seasons.
FollowedSeries? unmarkedSeason(
  FollowedSeries? known,
  int season,
  DateTime now,
  int Function() revision,
) {
  if (known == null || known.manual || known.reached.season < season) {
    return null;
  }
  final at = revision();
  return known.copyWith(
    watchedAt: now,
    revision: at,
    seasonWatches: {...known.seasonWatches, season: SeasonWatch(0, at, now)},
  );
}
