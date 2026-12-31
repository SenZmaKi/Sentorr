import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../imdb/models.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../player/launch.dart';
import '../../player/queue_builder.dart';
import '../../titles/airing.dart';
import '../../titles/pick_up.dart';
import 'title_format.dart';

/// What the button that looks for a torrent before a title is out says.
const searchAnywayLabel = 'Search anyway';

/// Titles not out yet offer a search instead of Play, unless a copy turned
/// up already.
extension EarlySearch on WidgetRef {
  /// Whether [title] is still to come and there is nothing of it to play.
  bool awaitsTitle(ImdbTitle title, {ImdbDate? released}) =>
      isUpcomingTitle(title, released: released) && _nothingOf(title.id);

  bool awaitsEpisode(ImdbEpisode episode) =>
      isUpcoming(episode) && _nothingOf(episode.title.id);

  bool _nothingOf(String id) =>
      watch(offlineStateProvider(id)) is NotDownloaded &&
      watch(partlyWatchedProvider(id)) == null;

  /// Opens the torrent picker for a movie that is not out; nothing plays or
  /// downloads until the viewer chooses.
  void searchTitleAnyway(ImdbTitle title, {ImdbDate? released}) =>
      _search(PlayTitle(title), partialDateLabel(released));

  void searchEpisodeAnyway(
    ImdbTitle series,
    ImdbEpisode episode, {
    int? season,
  }) => _search(
    PlayEpisode(series, episode, season: season),
    partialDateLabel(episode.releaseDate),
  );

  void _search(PlayRequest request, String? date) =>
      read(playbackLaunchProvider.notifier).start(
        request,
        early:
            '${date == null ? 'Not out yet.' : 'Not out until $date.'} '
            'Results may be fake or trailers.',
      );
}
