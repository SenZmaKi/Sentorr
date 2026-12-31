import 'latest_episode.dart';
import 'models.dart';

/// The episodes of a series that are news to its viewer.
class NewRelease {
  const NewRelease(this.update, this.episodes);
  final SeriesUpdate update;

  /// What they have not seen yet, oldest first; never empty.
  final List<ReleasedEpisode> episodes;

  /// Where to start.
  ReleasedEpisode get next => episodes.first;

  /// A later season of which they have seen nothing.
  bool get newSeason =>
      update.season > 1 && next.number == (season: update.season, episode: 1);

  /// The whole season came out at once, e.g. a streaming drop.
  bool get seasonDrop =>
      episodes.length > 1 &&
      next.number.episode == 1 &&
      next.number.season == update.season &&
      _day(next.aired) == _day(update.aired);
}

/// How long episodes and returning seasons stay news.
const recentEpisode = Duration(days: 45), recentSeason = Duration(days: 120);

/// Whether [series] may still have news: it is running, or ended recently
/// enough for its last episodes to count.
bool mayHaveNews(FollowedSeries series, {DateTime? now}) {
  final ended = series.series.endYear;
  return ended == null ||
      ended >= (now ?? DateTime.now()).subtract(recentSeason).year;
}

/// Whether the episode the viewer reached is still to be finished.
bool _partway(FollowedSeries followed) =>
    followed.place?.finished == false &&
    followed.place!.number == followed.newAfter;

bool _watched(FollowedSeries followed, ReleasedEpisode e) => followed.watched(
  e.episode.title.id,
  season: e.number.season,
  episode: e.number.episode,
);

/// Everything out after where [followed] stopped, one left partway included.
/// Null when there is nothing, or when the viewer is so far behind that
/// [update] does not reach back to them.
NewRelease? _unseen(FollowedSeries followed, SeriesUpdate update) {
  final after = followed.newAfter;
  final released = update.released;
  if (released.isEmpty || after.season < released.first.number.season) {
    return null;
  }
  final episodes = [
    for (final e in released)
      if (compareEpisodes(e.number, after) case final order
          when (order > 0 && !_watched(followed, e)) ||
              (order == 0 && _partway(followed)))
        e,
  ];
  return episodes.isEmpty ? null : NewRelease(update, episodes);
}

/// What is new for [followed]: recent releases, for a viewer who was caught
/// up before them. Missing several does not hide them; being behind on old
/// episodes does.
NewRelease? newReleaseFor(
  FollowedSeries followed,
  SeriesUpdate update, {
  DateTime? now,
}) {
  final release = _unseen(followed, update);
  if (release == null) return null;
  final today = now ?? DateTime.now();
  bool recent(DateTime? at, Duration window) =>
      at != null && today.difference(at) < window + const Duration(days: 1);
  final fresh =
      recent(update.aired, recentEpisode) ||
      (release.newSeason && recent(update.premiered, recentSeason));
  if (!fresh) return null;
  return release.newSeason ||
          recent(release.next.aired, recentEpisode) ||
          _sinceWatching(followed, release)
      ? release
      : null;
}

/// What to tell [followed]'s viewer about, or null: they were caught up,
/// it came out since, and they have neither been told nor started it. One
/// that aired before they caught up is no news.
NewRelease? newsFor(FollowedSeries followed, SeriesUpdate update) {
  final release = _unseen(followed, update);
  if (release == null ||
      followed.notified == update.episode.title.id ||
      _partway(followed) ||
      !_sinceWatching(followed, release)) {
    return null;
  }
  return release;
}

bool _sinceWatching(FollowedSeries followed, NewRelease release) =>
    !release.next.aired.isBefore(_day(followed.newSince));

DateTime _day(DateTime at) => DateTime(at.year, at.month, at.day);
