import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../imdb/models.dart';
import '../../player/launch.dart';
import '../../player/models.dart';
import '../../player/queue_builder.dart';
import '../../player/session.dart';
import '../../titles/pick_up.dart';
import '../../watching/models.dart';
import '../components/app_shell.dart';
import 'player_view.dart';
import 'title_format.dart';
import 'title_route.dart';

final _log = Logger('sentorr.play');

/// Counts [PlayMedia.playOrPickUp] calls, so only the latest one plays.
var _pickUps = 0;

/// What is open in the player, wherever it is docked.
final nowPlayingProvider = Provider<PlaybackItem?>(
  (ref) => ref.watch(playerSessionProvider.select((s) => s?.current)),
);

/// Play requests find a torrent first; the player opens once one is chosen.
/// Asking for what is already playing returns to it instead.
extension PlayMedia on WidgetRef {
  void _start(PlayRequest request) =>
      read(nowPlayingProvider)?.id == request.subject.id
      ? returnToPlayer()
      : read(playbackLaunchProvider.notifier).start(request);

  void returnToPlayer() {
    // Overrides a lookup still under way for something else.
    _pickUps++;
    read(playerViewProvider.notifier).expand();
  }

  /// A movie, or a series from its first episode.
  void playTitle(ImdbTitle title, {int? season}) =>
      _start(PlayTitle(title, season: season));

  /// [title] from [pick] when it has something to play, else the start.
  void playFrom(ImdbTitle title, PickUp? pick) => switch (pick?.item) {
    final item? => playItem(item),
    null => playTitle(title),
  };

  /// [title] where the viewer left off, using the same saved metadata as
  /// its Continue label. Missing metadata uses the provider lookup.
  /// The card asking may be gone by the time the lookup returns, and the
  /// viewer may have chosen something else, which then stands.
  Future<void> playOrPickUp(ImdbTitle title) async {
    final id = title.id;
    if (isPlaying(read(nowPlayingProvider), id)) return returnToPlayer();
    final container = ProviderScope.containerOf(context, listen: false);
    final request = ++_pickUps;
    Object choices() => (
      container.read(playbackLaunchProvider),
      container.read(playerSessionProvider)?.request,
      container.read(openRoutesProvider),
      container.read(appDestinationProvider),
    );
    final before = choices();
    final launch = read(playbackLaunchProvider.notifier);
    final routes = read(openRoutesProvider.notifier);
    PickUp? pick;
    try {
      if (read(pickUpProvider(id)).hasError) {
        invalidate(pickUpProvider(id));
      }
      final saved = read(pickUpProvider(id));
      pick = saved.hasValue && !saved.isLoading
          ? saved.value
          : await read(pickUpProvider(id).future);
    } on Object catch (error) {
      // Keep the failed lookup retryable instead of restarting the series.
      _log.info('Could not find where to continue $id: $error');
      return;
    }
    if (request != _pickUps || choices() != before) {
      _log.info('Not playing $id: something else was chosen meanwhile');
      return;
    }
    if (pick?.caughtUp == true) {
      routes.open(title);
      return;
    }
    launch.start(switch (pick?.item) {
      final item? => requestFor(item),
      null => PlayTitle(title),
    });
  }

  /// One episode, continuing through the rest of its season.
  void playEpisode(ImdbTitle series, ImdbEpisode episode, {int? season}) =>
      _start(PlayEpisode(series, episode, season: season));

  /// [item] as a movie or an episode; a saved position resumes.
  void playItem(PlaybackItem item) => _start(requestFor(item));

  /// Picks [entry] back up; the player resumes where it stopped.
  void resume(WatchEntry entry) => playItem(entry.item);
}

/// Whether [item] is the movie [titleId] or an episode of that series.
bool isPlaying(PlaybackItem? item, String titleId) =>
    (item?.series ?? item?.title)?.id == titleId;

/// The request that plays [item]: a movie, or its episode onward.
PlayRequest requestFor(PlaybackItem item) => switch (item.series) {
  null => PlayTitle(item.title),
  final series => PlayEpisode(
    series,
    ImdbEpisode(
      title: item.title,
      seasonNumber: item.season,
      episodeNumber: item.episode,
    ),
    season: item.season,
  ),
};

/// "Resume", "Resume S1 E3", "Continue S1 E4", or "Play" with nothing to
/// pick up, or "Caught up" after a successful empty episode lookup.
String pickUpLabel(PickUp? pick) => switch (pick) {
  PickUp(item: final item?, resume: true) =>
    item.isEpisode
        ? 'Resume ${episodeCode(item.season, item.episode)}'
        : 'Resume',
  PickUp(item: final item?) =>
    'Continue ${episodeCode(item.season, item.episode)}',
  PickUp(pending: true) => 'Continue',
  PickUp() => 'Caught up',
  _ => 'Play',
};
