import 'dart:typed_data';

import '../../sync/session/shared_session.dart';
import '../linked/linked_playback.dart';
import '../models.dart';
import 'state.dart';

/// What the system's controls show of [session] at [now]. [device] is where
/// it plays, or null for here, and [ceiling] how far its volume goes.
MediaSessionState mediaSessionState(
  SharedSession session, {
  required Duration now,
  required bool hasNext,
  Uint8List? artwork,
  LinkedDevice? device,
  double ceiling = 100,
}) => MediaSessionState(
  title: session.item.name,
  subtitle: device?.inReach == false ? 'Out of reach' : _subtitle(session.item),
  artwork: artwork,
  status: switch (session.status) {
    SessionStatus.playing => MediaSessionStatus.playing,
    SessionStatus.buffering => MediaSessionStatus.buffering,
    SessionStatus.preparing =>
      session.wanted ? MediaSessionStatus.buffering : MediaSessionStatus.paused,
    SessionStatus.paused ||
    SessionStatus.ended ||
    SessionStatus.failed => MediaSessionStatus.paused,
  },
  position: session.anchor.positionAt(now),
  duration: session.duration > Duration.zero ? session.duration : null,
  speed: session.speed,
  hasNext: hasNext,
  hasPrevious: session.index > 0,
  device: device == null
      ? null
      : MediaSessionDevice(
          name: device.name,
          volume: session.volume.clamp(0, ceiling).toDouble(),
          maxVolume: ceiling,
        ),
);

String? _subtitle(PlaybackItem item) => item.isEpisode
    ? '${item.series!.title} · S${item.season} E${item.episode}'
    : null;

/// Whether the system would show the same for both. It moves the position on
/// by itself, so that is compared by its [PositionAnchor] instead.
bool sameMediaState(MediaSessionState a, MediaSessionState b) =>
    _shown(a) == _shown(b);

Object _shown(MediaSessionState s) => (
  s.title,
  s.subtitle,
  // The same bytes are the same instance.
  identityHashCode(s.artwork),
  s.status,
  s.duration,
  s.speed,
  s.hasNext,
  s.hasPrevious,
  (s.device?.name, s.device?.volume.round(), s.device?.maxVolume.round()),
);
