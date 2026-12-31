import 'dart:typed_data';

enum MediaSessionStatus { playing, paused, buffering }

/// The paired device showing the picture, whose volume this phone's
/// buttons change.
class MediaSessionDevice {
  const MediaSessionDevice({
    required this.name,
    required this.volume,
    this.maxVolume = 100,
  });

  final String name;

  /// The device's own level, in the units of [maxVolume].
  final double volume;
  final double maxVolume;
}

/// What the system's media controls show. The system moves [position] on at
/// [speed] by itself, so a new state is needed only when something changes:
/// play, pause, seek, stall, speed, item or volume. Never on a timer.
class MediaSessionState {
  const MediaSessionState({
    required this.title,
    required this.status,
    required this.position,
    this.subtitle,
    this.artwork,
    this.duration,
    this.speed = 1,
    this.hasNext = false,
    this.hasPrevious = false,
    this.device,
  });

  final String title;
  final String? subtitle;

  /// An encoded image. Pass the same instance while it is unchanged; it is
  /// sent to the system only when it differs.
  final Uint8List? artwork;
  final MediaSessionStatus status;
  final Duration position;

  /// Null while unknown, which also turns seeking off.
  final Duration? duration;
  final double speed;
  final bool hasNext;
  final bool hasPrevious;

  /// Null while this device plays, leaving the volume buttons to Android.
  final MediaSessionDevice? device;

  /// Everything but [artwork], which is only sent when it changes.
  Map<String, Object?> toMessage() => {
    'title': title,
    'subtitle': subtitle,
    'status': status.name,
    'position': position.inMilliseconds,
    'duration': switch (duration) {
      final d? when d > Duration.zero => d.inMilliseconds,
      _ => null,
    },
    'speed': speed,
    'hasNext': hasNext,
    'hasPrevious': hasPrevious,
    'device': device?.name,
    'volume': device?.volume.round(),
    'maxVolume': device?.maxVolume.round(),
  };
}
