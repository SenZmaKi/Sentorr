import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';

/// A player newly opened on [count] episodes.
PlayerSession openPlayer({
  int count = 3,
  int index = 0,
  Map<String, Duration> starts = const {},
}) => PlayerSession(
  request: PlayTitle(ImdbTitle(id: 'tt1', title: 'Show')),
  starts: starts,
  queue: PlayQueue(
    items: [
      for (var i = 1; i <= count; i++)
        PlaybackItem(
          title: ImdbTitle(id: 'ep$i', title: 'Episode $i'),
          series: ImdbTitle(id: 'tt1', title: 'Show'),
          season: 1,
          episode: i,
        ),
    ],
    index: index,
    kind: QueueKind.episodes,
  ),
);
