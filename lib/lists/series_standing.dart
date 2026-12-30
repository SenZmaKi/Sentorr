import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../following/due_episodes.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../imdb/models.dart';
import '../imdb/repository.dart';

/// Where the viewer is in a series against what has aired.
sealed class SeriesStanding {
  const SeriesStanding();
}

/// Partway through [at].
final class OnEpisode extends SeriesStanding {
  const OnEpisode(this.at);
  final EpisodeNumber at;
}

/// Saw the episode before [next], which has aired.
final class UpNext extends SeriesStanding {
  const UpNext(this.next);
  final EpisodeNumber next;
}

/// Saw [season]'s finale with more aired after it.
final class SeasonDone extends SeriesStanding {
  const SeasonDone(this.season);
  final int season;
}

/// Saw everything aired of a series still running.
final class CaughtUp extends SeriesStanding {
  const CaughtUp();
}

/// Saw everything of a series that has ended.
final class AllWatched extends SeriesStanding {
  const AllWatched();
}

/// Whether IMDb lists [series] as over.
bool hasEnded(ImdbTitle series) => series.endYear != null;

/// [followed]'s standing; null before any of it was watched. The next
/// episode is always one that is out, so a missing number or an episode
/// still to air is never named.
Future<SeriesStanding?> standingOf(
  ImdbRepository imdb,
  FollowedSeries followed, {
  CancelToken? cancel,
}) async {
  if (followed.manual) return null;
  final reached = followed.reached;
  Future<EpisodeNumber?> nextAfter(EpisodeNumber after) async {
    final next = (await dueEpisodes(
      imdb,
      followed,
      after: after,
      limit: 1,
      cancel: cancel,
    )).firstOrNull;
    return next == null ? null : (season: next.season!, episode: next.episode!);
  }

  for (final season in followed.seasonWatches.keys.toList()..sort()) {
    final through = followed.seasonWatches[season]!.through;
    if (through == null || season > reached.season) continue;
    final next = await nextAfter((season: season, episode: through));
    if (next != null &&
        next.season == season &&
        compareEpisodes(next, reached) <= 0) {
      return UpNext(next);
    }
  }
  if (!followed.seen(reached)) return OnEpisode(reached);
  final next = await nextAfter(reached);
  if (next == null) {
    final details = await imdb.getTitleDetails(
      followed.id,
      previewLimit: 20,
      cancelToken: cancel,
    );
    return hasEnded(details.title) ? const AllWatched() : const CaughtUp();
  }
  return next.season > reached.season
      ? SeasonDone(reached.season)
      : UpNext(next);
}

/// [seriesId]'s standing, from cached IMDb answers where it can; null
/// before any of it was watched or while it cannot be worked out.
final seriesStandingProvider = FutureProvider.autoDispose
    .family<SeriesStanding?, String>((ref, seriesId) async {
      // Notification/download preferences and playback timestamps do not
      // change standing. Keep their updates from restarting metadata work.
      ref.watch(
        followedProvider(seriesId).select(
          (s) => (
            s?.reached,
            s == null ? null : s.progress >= FollowedSeries.caughtUpFraction,
            s?.manual,
            s?.seasonWatches,
          ),
        ),
      );
      final followed = ref.read(followedProvider(seriesId));
      if (followed == null) return null;
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return standingOf(
        ref.watch(imdbRepositoryProvider),
        followed,
        cancel: cancel,
      );
    });
