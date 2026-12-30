import '../imdb/models.dart';

/// The moment an episode dated [date] counts as aired, the same for every
/// viewer: once that day has ended in US Pacific time (its standard UTC−8,
/// the latest US broadcast zone). Counting from local midnight would show
/// viewers far ahead of US time episodes before they air. Null undated.
DateTime? airDate(ImdbDate? date) {
  final (year, month, day) = (date?.year, date?.month, date?.day);
  if (year == null || month == null || day == null) return null;
  return DateTime.utc(year, month, day + 1, 8);
}

/// Whether [date] is known to be still to come. A date missing its day or
/// month counts from the earliest it could be; no date at all is not known
/// to be upcoming.
bool isUpcomingDate(ImdbDate? date, {DateTime? now}) {
  final year = date?.year;
  if (year == null) return false;
  final airs =
      airDate(date) ?? DateTime.utc(year, date?.month ?? 1, date?.day ?? 1);
  return airs.isAfter(now ?? DateTime.now());
}

/// Whether [date] has certainly passed: a date missing its day or month
/// counts from the latest it could be, and no date at all has not.
bool hasPassed(ImdbDate? date, {DateTime? now}) {
  final year = date?.year;
  if (year == null) return false;
  final latest =
      airDate(date) ?? DateTime.utc(year, (date?.month ?? 12) + 1, 1, 8);
  return !latest.isAfter(now ?? DateTime.now());
}

/// Whether [episode] is known to be still to air, so there is nothing to
/// play yet. One with no date at all stays playable, since old seasons
/// often lack dates.
bool isUpcoming(ImdbEpisode episode, {DateTime? now}) =>
    isUpcomingDate(episode.releaseDate, now: now);

/// Whether [title] is known to be still to come out, by its full release
/// date where [released] knows it, else its year.
bool isUpcomingTitle(ImdbTitle title, {ImdbDate? released, DateTime? now}) =>
    isUpcomingDate(
      released?.year != null ? released : ImdbDate(year: title.releaseYear),
      now: now,
    );

/// Whether everything [series] has is out, as a past final year says.
bool allAired(ImdbTitle series, {DateTime? now}) =>
    series.endYear != null && series.endYear! < (now ?? DateTime.now()).year;

/// The episodes of one [season]'s listing that are out: what counts as
/// watched, downloaded or left to watch for the season as a whole. One
/// without a full date is taken to be out once a later episode of the
/// season is, or when [all] of the season must be, as when a later season
/// has aired: skipping it would leave a gap.
List<ImdbEpisode> airedEpisodesOf(
  Iterable<ImdbEpisode> season, {
  bool all = false,
  DateTime? now,
}) {
  final last = [
    for (final e in season)
      if (hasPassed(e.releaseDate, now: now)) e.episodeNumber ?? 0,
  ].fold(0, (a, b) => a > b ? a : b);
  return [
    for (final e in season)
      if (hasPassed(e.releaseDate, now: now) ||
          (!isUpcoming(e, now: now) &&
              (all || (e.episodeNumber != null && e.episodeNumber! < last))))
        e,
  ];
}

/// The number of the last episode of [season] that is out, 0 before any is;
/// see [airedEpisodesOf].
int lastAiredOf(
  Iterable<ImdbEpisode> season, {
  bool all = false,
  DateTime? now,
}) => airedEpisodesOf(
  season,
  all: all,
  now: now,
).fold(0, (last, e) => (e.episodeNumber ?? 0) > last ? e.episodeNumber! : last);
