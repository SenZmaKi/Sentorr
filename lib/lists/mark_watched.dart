import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../following/season_episodes.dart';
import '../imdb/models.dart';
import '../titles/airing.dart';
import 'completed_episodes.dart';
import 'models.dart';
import 'notifier.dart';
import 'series_standing.dart';

/// Whether the viewer has watched an episode of a series, by its id.
final episodeSeenProvider = Provider.family<bool, (String, EpisodeRef)>((
  ref,
  key,
) {
  final (seriesId, e) = key;
  return ref
          .watch(followedProvider(seriesId))
          ?.watched(e.id, season: e.season, episode: e.episode) ??
      false;
});

final watchedMarkerProvider = Provider<WatchedMarker>(WatchedMarker.new);

/// Marks episodes and whole seasons watched or not, for what the viewer saw
/// elsewhere, and moves the series to the list that fits.
class WatchedMarker {
  WatchedMarker(this._ref);
  final Ref _ref;

  FollowedSeriesNotifier get _following =>
      _ref.read(followedSeriesProvider.notifier);

  /// Clears only this season's watched status.
  Future<void> unmarkSeason(ImdbTitle series, int season) async {
    await _following.unmarkSeasons(series.id, [season]);
    await _reopen(series);
  }

  /// Marks every episode of [season] that is out watched.
  Future<void> markSeason(ImdbTitle series, int season) async {
    final page = await seasonEpisodes(
      _ref.read(imdbRepositoryProvider),
      series.id,
      season,
    );
    await mark(series, [
      for (final e in airedEpisodesOf(page.items, all: allAired(series)))
        episodeRef(e, season),
    ]);
  }

  /// Marks every episode of [series] up to and including [episode] watched.
  Future<void> markThrough(ImdbTitle series, EpisodeNumber episode) async =>
      mark(
        series,
        await airedRefs(
          _ref.read(imdbRepositoryProvider),
          series.id,
          through: episode,
        ),
      );

  /// Marks exactly [episodes] watched. A series on no list, or only
  /// planned, is now being watched, or completed when that was all of a
  /// series that has ended.
  Future<void> mark(ImdbTitle series, List<EpisodeRef> episodes) async {
    if (episodes.isEmpty) return;
    await _following.mark(series, episodes, watched: true);
    final followed = _ref.read(followedProvider(series.id));
    final lists = _ref.read(watchListsProvider.notifier);
    final status = lists.statusOf(series.id);
    final done =
        followed != null &&
        await standingOf(_ref.read(imdbRepositoryProvider), followed)
            is AllWatched;
    if (done && status != WatchStatus.completed) {
      await lists.set(series, WatchStatus.completed);
    } else if (status == null || status == WatchStatus.planned) {
      await lists.set(series, WatchStatus.watching);
    }
  }

  /// Marks exactly [episodes] unwatched.
  Future<void> unmark(ImdbTitle series, List<EpisodeRef> episodes) async {
    await _following.mark(series, episodes, watched: false);
    await _reopen(series);
  }

  /// With something left to watch, [series] is no longer completed.
  Future<void> _reopen(ImdbTitle series) async {
    final lists = _ref.read(watchListsProvider.notifier);
    if (lists.statusOf(series.id) == WatchStatus.completed) {
      await lists.set(series, WatchStatus.watching);
    }
  }
}
