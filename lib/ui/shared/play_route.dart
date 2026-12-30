import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../imdb/models.dart';
import '../../player/engine.dart';
import '../../player/launch.dart';
import '../../player/models.dart';
import '../../player/queue_builder.dart';
import '../../player/session.dart';
import '../../titles/pick_up.dart';
import '../../watching/models.dart';
import 'player_view.dart';
import 'title_format.dart';
import 'title_route.dart';

/// Play requests find a torrent first; the player opens once one is chosen.
/// If the requested movie or episode is already open in a minimized player,
/// it simply expands the existing player instead of re-resolving and buffering.
extension PlayMedia on WidgetRef {
  bool _expandIfAlreadyPlaying({String? itemId, String? titleId}) {
    final session = read(playerSessionProvider);
    if (session == null) return false;
    final currentId = session.current?.id;
    final subjectId = session.request.subject.id;
    final matches =
        (itemId != null && currentId == itemId) ||
        (titleId != null && (currentId == titleId || subjectId == titleId));
    if (!matches) return false;
    read(playerViewProvider.notifier).expand();
    final player = read(playbackEngineProvider).player;
    if (!player.state.playing) {
      player.play();
    }
    return true;
  }

  /// A movie, or a series from its first episode.
  void playTitle(ImdbTitle title, {int? season}) {
    if (_expandIfAlreadyPlaying(titleId: title.id)) return;
    read(playbackLaunchProvider.notifier)
        .start(PlayTitle(title, season: season));
  }

  /// [title] from [pick] when it has something to play, else the start.
  void playFrom(ImdbTitle title, PickUp? pick) => switch (pick?.item) {
    final item? => playItem(item),
    null => playTitle(title),
  };

  /// [title] where the viewer left off, using the same saved metadata as
  /// its Continue label. Missing metadata uses the provider lookup.
  /// The card asking may be gone by the time the lookup returns.
  Future<void> playOrPickUp(ImdbTitle title) async {
    final id = title.id;
    if (_expandIfAlreadyPlaying(titleId: id)) return;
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
    } on Object {
      // Keep the failed lookup retryable instead of restarting the series.
      return;
    }
    if (pick?.caughtUp == true) {
      routes.open(title);
      return;
    }
    if (pick?.item case final item?) {
      if (_expandIfAlreadyPlaying(itemId: item.id, titleId: id)) return;
      launch.start(requestFor(item));
      return;
    }
    launch.start(PlayTitle(title));
  }

  /// One episode, continuing through the rest of its season.
  void playEpisode(ImdbTitle series, ImdbEpisode episode, {int? season}) {
    if (_expandIfAlreadyPlaying(itemId: episode.title.id)) return;
    read(playbackLaunchProvider.notifier)
        .start(PlayEpisode(series, episode, season: season));
  }

  /// [item] as a movie or an episode; a saved position resumes.
  void playItem(PlaybackItem item) {
    if (_expandIfAlreadyPlaying(
      itemId: item.id,
      titleId: item.series?.id ?? item.title.id,
    )) {
      return;
    }
    read(playbackLaunchProvider.notifier).start(requestFor(item));
  }

  /// Picks [entry] back up; the player resumes where it stopped.
  void resume(WatchEntry entry) => playItem(entry.item);
}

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
