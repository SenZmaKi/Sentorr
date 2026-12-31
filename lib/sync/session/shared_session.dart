import '../../player/cache_ranges.dart';
import '../../player/models.dart';
import '../../player/playback_tracks.dart';

enum SessionStatus { preparing, playing, paused, buffering, ended, failed }

/// Where playback was, so anyone can work out where it is without being
/// told every second.
class PositionAnchor {
  const PositionAnchor({
    required this.position,
    required this.rate,
    required this.at,
  });

  final Duration position;

  /// How fast it moves on; 0 while it stands still, whatever the speed set.
  final double rate;

  /// On the renderer's `LinkHub.now`.
  final Duration at;

  /// The position when the renderer's clock shows [now]. Never before
  /// [position]: a clock offset is only measured so well.
  Duration positionAt(Duration now) =>
      now <= at ? position : position + (now - at) * rate;
}

/// Playback on one device as the others see and control it. Only the device
/// showing the picture writes it; see docs/sync/ECOSYSTEM.md.
class SharedSession {
  const SharedSession({
    required this.id,
    required this.epoch,
    required this.items,
    required this.index,
    required this.status,
    required this.wanted,
    required this.anchor,
    required this.duration,
    this.profileId = defaultProfile,
    this.kind = QueueKind.recommendations,
    this.more = false,
    this.problem,
    this.buffered = const [],
    this.speed = 1,
    this.volume = 100,
    this.tracks = const PlaybackTracks(),
    this.captions = const PlaybackCaptions(),
    this.delays = const (
      audio: Duration.zero,
      captions: Duration.zero,
      remembered: false,
    ),
  });

  static const defaultProfile = 'default';

  /// Kept when it moves to another device.
  final String id;
  final String profileId;

  /// One higher after every move. Of two devices with the same session, the
  /// higher one has it.
  final int epoch;

  /// The queue, or the part of a long one around [index].
  final List<PlaybackItem> items;
  final int index;
  final QueueKind kind;

  /// More follows [items] than is listed or loaded.
  final bool more;
  final SessionStatus status;

  /// Whether the viewer wants it playing, which a play button shows. Can be
  /// true while it is still preparing.
  final bool wanted;

  /// Why it failed, in the viewer's terms.
  final String? problem;
  final PositionAnchor anchor;
  final Duration duration;

  /// As fractions of [duration].
  final List<TimelineSpan> buffered;
  final double speed;

  /// The renderer's own, 0 to 200.
  final double volume;
  final PlaybackTracks tracks;
  final PlaybackCaptions captions;
  final PlaybackDelays delays;

  PlaybackItem get item => items[index];
}
