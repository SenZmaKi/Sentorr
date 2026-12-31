import 'package:flutter/foundation.dart';

import '../../sync/session/shared_session.dart';
import '../models.dart';
import '../playback_tracks.dart';
import '../queue_builder.dart';
import '../session.dart';
import '../stream/stream_status.dart';

/// Another device's [session] as the player's UI knows one. What only that
/// device needs, such as the torrents chosen, is not told and stays empty.
PlayerSession linkedPlayerSession(
  SharedSession session, {
  bool resolving = false,
}) {
  final item = session.item;
  final episodes =
      session.kind == QueueKind.episodes &&
      session.items.every((i) => i.isEpisode);
  return PlayerSession(
    request: PlayTitle(item.series ?? item.title, season: item.season),
    queue: PlayQueue(
      items: session.items,
      index: session.index,
      // Which films make up a collection is not told, so it is plain Up next.
      kind: episodes ? QueueKind.episodes : QueueKind.recommendations,
      // Only says that there is more; that device fetches it.
      nextSeason: episodes && session.more
          ? session.items.last.season ?? 1
          : null,
    ),
    resolving: resolving,
  );
}

/// Whether both would make the same [linkedPlayerSession].
bool sameQueue(SharedSession a, SharedSession b) =>
    a.index == b.index &&
    a.kind == b.kind &&
    a.more == b.more &&
    listEquals(
      [for (final i in a.items) i.id],
      [for (final i in b.items) i.id],
    );

StreamStatus linkedStreamStatus(SharedSession session) => StreamStatus(
  stage: switch (session.status) {
    SessionStatus.preparing => StreamStage.preparing,
    SessionStatus.failed => StreamStage.failed,
    SessionStatus.playing ||
    SessionStatus.paused ||
    SessionStatus.buffering ||
    SessionStatus.ended => StreamStage.streaming,
  },
  problem: session.status == SessionStatus.failed
      ? session.problem ?? 'It couldn’t be played.'
      : null,
);

/// [session] while the item at [index] is on its way, before its device says
/// so. For the one already open, [from] where it stopped.
SharedSession opening(
  SharedSession session,
  int index, {
  Duration from = Duration.zero,
}) {
  final item = session.items[index];
  return SharedSession(
    id: session.id,
    profileId: session.profileId,
    epoch: session.epoch,
    items: session.items,
    index: index,
    kind: session.kind,
    more: session.more,
    status: SessionStatus.preparing,
    wanted: true,
    anchor: PositionAnchor(position: from, rate: 0, at: session.anchor.at),
    duration: index == session.index
        ? session.duration
        : item.runtime ?? Duration.zero,
    speed: session.speed,
    volume: session.volume,
    delays: session.delays,
  );
}

/// [tracks] with the viewer's own choices in place.
PlaybackTracks choosing(
  PlaybackTracks tracks,
  PlaybackCaptions captions, {
  String? audio,
  String? caption,
}) {
  MediaTrack? named(List<MediaTrack> all, String id) =>
      all.where((t) => t.id == id).firstOrNull;
  return PlaybackTracks(
    audio: tracks.audio,
    playing: audio == null
        ? tracks.playing
        : named(tracks.audio, audio) ?? tracks.playing,
    failed: audio == null ? tracks.failed : null,
    captions: caption == null
        ? tracks.captions
        : named(captions.tracks, caption) ?? tracks.captions,
  );
}

/// The same for [captions].
PlaybackCaptions captioning(
  PlaybackCaptions captions, {
  bool? enabled,
  String? chosen,
}) => PlaybackCaptions(
  enabled: enabled ?? captions.enabled,
  tracks: captions.tracks,
  fileId: chosen == null
      ? captions.fileId
      : captions.tracks.any((t) => t.id == chosen && t.file)
      ? chosen
      : null,
);
