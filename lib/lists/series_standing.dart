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

/// Nothing left in [season] after the episode watched last, but more aired
/// after it.
final class SeasonDone extends SeriesStanding {
  const SeasonDone(this.season);
  final int season;
}

/// Nothing more to watch after the episode watched last: the rest has yet to
/// air, or was skipped in a series that has ended.
final class CaughtUp extends SeriesStanding {
  const CaughtUp({this.skipped = false});

  /// The series has ended, but the viewer passed over some of it.
  final bool skipped;
}

/// Saw everything of a series that has ended.
final class AllWatched extends SeriesStanding {
  const AllWatched();
}

/// Whether [followed] has seen the end of its series: episodes passed over
/// on the way do not keep it open, ones marked unwatched do.
bool sawTheEnd(SeriesStanding? standing, FollowedSeries followed) =>
    switch (standing) {
      AllWatched() => true,
      CaughtUp(skipped: true) => !followed.leftOpen,
      _ => false,
    };

/// Whether IMDb lists [series] as over.
bool hasEnded(ImdbTitle series) => series.endYear != null;

/// [followed]'s standing; null before any of it was watched. The next
/// episode is always one that is out, so a missing number or an episode
/// still to air is never named. Episodes skipped on the way do not come
/// next, but keep a series that has ended from being all watched.
Future<SeriesStanding?> standingOf(
  ImdbRepository imdb,
  FollowedSeries followed, {
  CancelToken? cancel,
}) async {
  final place = followed.place;
  if (place == null) return null;
  if (!place.finished) return OnEpisode(place.number);
  final next = (await dueEpisodes(
    imdb,
    followed,
    limit: 1,
    cancel: cancel,
  )).firstOrNull;
  if (next != null) {
    // Marked unwatched or watched again, a season has only just begun.
    return next.season! > place.number.season && place.number.episode > 0
        ? SeasonDone(place.number.season)
        : UpNext((season: next.season!, episode: next.episode!));
  }
  final details = await imdb.getTitleDetails(
    followed.id,
    previewLimit: 20,
    cancelToken: cancel,
  );
  if (!hasEnded(details.title)) return const CaughtUp();
  final left = await unwatchedEpisodes(
    imdb,
    followed,
    limit: 1,
    cancel: cancel,
  );
  return left.isEmpty ? const AllWatched() : const CaughtUp(skipped: true);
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
            s?.place?.number,
            s?.place?.finished,
            s?.place?.again,
            s?.marks.episodes,
            s?.marks.resets,
            s?.before?.toString(),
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
