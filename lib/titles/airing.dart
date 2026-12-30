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

/// Whether [episode] is known to be still to air, so there is nothing to
/// play yet. A date missing its day or month counts from the earliest it
/// could be; one with no date at all is not known to be upcoming, since old
/// seasons often lack dates, and stays playable.
bool isUpcoming(ImdbEpisode episode, {DateTime? now}) {
  final date = episode.releaseDate;
  final year = date?.year;
  if (year == null) return false;
  final airs =
      airDate(date) ?? DateTime.utc(year, date?.month ?? 1, date?.day ?? 1);
  return airs.isAfter(now ?? DateTime.now());
}
