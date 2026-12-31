import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

import '../player_value.dart';
import '../track_selection.dart';

/// Rebuilds with the open file's tracks and those chosen from them.
class TrackState extends StatelessWidget {
  const TrackState({super.key, required this.player, required this.builder});

  final Player player;
  final Widget Function(BuildContext context, Tracks tracks, Track track)
  builder;

  @override
  Widget build(BuildContext context) => PlayerValue(
    stream: player.stream.tracks,
    initial: player.state.tracks,
    builder: (context, tracks) => PlayerValue(
      stream: player.stream.track,
      initial: player.state.track,
      builder: (context, reported) => PlayerTrackSelection(
        player: player,
        tracks: tracks,
        track: reported,
        builder: (track) => builder(context, tracks, track),
      ),
    ),
  );
}

bool isRealTrack(String id) => id != 'auto' && id != 'no';

List<AudioTrack> realAudio(Tracks t) =>
    t.audio.where((a) => isRealTrack(a.id)).toList();
