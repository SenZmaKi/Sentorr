import '../imdb/models.dart';
import '../player/models.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';
import 'models.dart';
import 'recovery.dart';

/// How watching and marking episodes changes a series' record. Each returns
/// null when nothing changes; [revision] is only taken otherwise.

/// Going straight on to the next episode past this much of one finishes it:
/// long credits can start well before [WatchPlace.finishedFraction].
const _movedOnFraction = .8;

/// [known] after [item] was watched up to [position], [fraction] of it.
/// [history] says what was watched of a series that has no record.
FollowedSeries? played(
  FollowedSeries? known,
  PlaybackItem item,
  Duration position,
  double fraction,
  DateTime now,
  int Function() revision, {
  List<WatchEntry> history = const [],
}) {
  final finished = fraction >= WatchPlace.finishedFraction;
  // Sampling a series does not start it.
  if ((known == null || known.manual) && position < WatchHistoryNotifier.minimumWatched) return null;
  final series = item.series!;
  final base = known ?? FollowedSeries(series: series, watchedAt: now);
  final number = FollowedSeries.numberOf(item), place = base.place;
  final done = <EpisodeRef>[
    if (finished && base.marks.watched(item.id, season: item.season) != true)
      refOf(item),
  ];
  var next = place;
  if (number != null && number.season > 0) {
    if (place?.number == number) {
      if (place!.progress != fraction) {
        next = WatchPlace(
          number,
          fraction,
          again: place.again,
          revision: 0,
          at: now,
        );
      }
    } else if (position >= WatchHistoryNotifier.minimumWatched || finished) {
      next = WatchPlace(
        number,
        fraction,
        again: base.watchedItem(item),
        revision: 0,
        at: now,
      );
      if (_leftFinished(base, number, history) case final left?) {
        done.add(left);
      }
    }
  }
  if (known != null && done.isEmpty && identical(next, place)) return null;
  final at = revision();
  // Watched in full before the series was taken off and started again.
  final seeded = known == null
      ? recoverWatched([base.copyWith(revision: at)], history).single
      : base;
  final marks = done.isEmpty
      ? seeded.marks
      : seeded.marks.mark(done, watched: true, revision: at, now: now);
  return seeded.marked(
    identical(next, place) ? marks : marks.at(next!.copyWith(revision: at)),
    now,
    at,
  );
}

/// The episode [base] was at, when [next] directly follows it and nearly
/// all of it was watched.
EpisodeRef? _leftFinished(
  FollowedSeries base,
  EpisodeNumber next,
  List<WatchEntry> history,
) {
  final place = base.place;
  if (place == null ||
      place.finished ||
      place.progress < _movedOnFraction ||
      !(next.season == place.number.season
          ? next.episode == place.number.episode + 1
          : next.season == place.number.season + 1 && next.episode == 1)) {
    return null;
  }
  for (final e in history) {
    if (e.key == base.id && FollowedSeries.numberOf(e.item) == place.number) {
      return base.watchedItem(e.item) ? null : refOf(e.item);
    }
  }
  return null;
}

/// [episodes] marked [watched] or not by hand. Marking moves the viewer on
/// past the last of them; unmarking takes them back to the first.
FollowedSeries? markedEpisodes(
  FollowedSeries? known,
  ImdbTitle series,
  Iterable<EpisodeRef> episodes,
  DateTime now,
  int Function() revision, {
  required bool watched,
}) {
  if (episodes.isEmpty || (known == null && !watched)) return null;
  final base = known ?? FollowedSeries(series: series, watchedAt: now);
  final numbers = <EpisodeNumber>[
    for (final e in episodes)
      if ((e.season, e.episode) case (final s?, final n?) when s > 0)
        (season: s, episode: n),
  ]..sort(compareEpisodes);
  final at = revision();
  final marks = base.marks.mark(
    episodes,
    watched: watched,
    revision: at,
    now: now,
  );
  final place = numbers.isEmpty
      ? null
      : watched
      ? _movedOn(base.place, numbers, at, now)
      : _movedBack(
          base.place,
          (season: numbers.first.season, episode: numbers.first.episode - 1),
          at,
          now,
        );
  return base.marked(place == null ? marks : marks.at(place), now, at);
}

/// Null when the viewer stays where they are.
WatchPlace? _movedOn(
  WatchPlace? place,
  List<EpisodeNumber> marked,
  int revision,
  DateTime now,
) {
  final last = marked.last;
  if (place == null ||
      // A rewatch stays where it is.
      (!place.again && compareEpisodes(last, place.number) > 0)) {
    return WatchPlace(last, 1, revision: revision, at: now);
  }
  // What was left partway needs no finishing any more.
  return !place.finished && marked.contains(place.number)
      ? WatchPlace(
          place.number,
          1,
          again: place.again,
          revision: revision,
          at: now,
        )
      : null;
}

/// Null when the viewer had not got past [to].
WatchPlace? _movedBack(
  WatchPlace? place,
  EpisodeNumber to,
  int revision,
  DateTime now,
) => place != null && compareEpisodes(place.number, to) > 0
    ? WatchPlace(to, 1, revision: revision, at: now)
    : null;

/// Every episode out so far seen, which also ends a rewatch.
FollowedSeries? markedAll(
  FollowedSeries? known,
  ImdbTitle series,
  Iterable<EpisodeRef> episodes,
  DateTime now,
  int Function() revision,
) {
  final next = markedEpisodes(
    known,
    series,
    episodes,
    now,
    revision,
    watched: true,
  );
  if (next == null) return null;
  final last = episodes
      .where((e) => (e.season ?? 0) > 0 && e.episode != null)
      .map((e) => (season: e.season!, episode: e.episode!))
      .fold<EpisodeNumber>(
        next.place?.number ?? FollowedSeries.notStarted,
        (a, b) => compareEpisodes(a, b) >= 0 ? a : b,
      );
  return next.copyWith(
    marks: next.marks.at(WatchPlace(last, 1, revision: next.revision, at: now)),
  );
}

/// [seasons] unwatched as a whole, for which none of their episodes need be
/// known. Null when the viewer got to none of them.
FollowedSeries? unmarkedSeasons(
  FollowedSeries? known,
  Iterable<int> seasons,
  DateTime now,
  int Function() revision,
) {
  if (known == null) return null;
  final specials = known.marks.episodes.values.any((m) => m.season == 0);
  final reached = [
    for (final season in seasons)
      if (season <= known.reached.season && (season > 0 || specials)) season,
  ]..sort();
  if (reached.isEmpty) return null;
  final at = revision();
  final marks = known.marks.reset(reached, at);
  final first = reached.where((s) => s > 0).firstOrNull;
  final place = first == null
      ? null
      : _movedBack(known.place, (season: first, episode: 0), at, now);
  return known.marked(place == null ? marks : marks.at(place), now, at);
}

/// Back at the first episode to watch it all again; what was watched stays
/// watched. A rewatch already under way goes on unless [restart].
FollowedSeries? rewatchedFromStart(
  FollowedSeries? known,
  DateTime now,
  int Function() revision, {
  required bool restart,
}) {
  final place = known?.place;
  if (place == null || (place.again && !restart)) return null;
  final at = revision();
  return known!.marked(
    known.marks.at(
      WatchPlace(
        WatchPlace.beforeFirst,
        1,
        again: true,
        revision: at,
        at: now,
      ),
    ),
    now,
    at,
  );
}

/// A rewatch called off before its first episode: back at the furthest one.
FollowedSeries? rewatchCalledOff(
  FollowedSeries? known,
  DateTime now,
  int Function() revision,
) {
  final place = known?.place;
  if (place == null ||
      !place.again ||
      place.number != WatchPlace.beforeFirst ||
      known!.reached == WatchPlace.beforeFirst) {
    return null;
  }
  final at = revision();
  return known.marked(
    known.marks.at(WatchPlace(known.reached, 1, revision: at, at: now)),
    now,
    at,
  );
}
