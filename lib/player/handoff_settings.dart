import '../settings/file_delays.dart';
import '../settings/playback_preferences.dart';

/// Playback intent for this viewing session, independent of device paths,
/// torrent/cache settings and other titles' saved preferences.
class HandoffSettings {
  const HandoffSettings({
    required this.volume,
    required this.speed,
    required this.item,
    this.delays,
  });
  final double volume, speed;
  final ItemPlaybackPreferences item;

  /// The playing file's; null from a device that does not send them, which
  /// leaves this one's own.
  final FileDelays? delays;

  PlaybackPreferences applyTo(
    PlaybackPreferences local,
    String itemId, {
    String? file,
  }) {
    final next = local
        .copyWith(volume: volume, speed: speed)
        .updateItem(itemId, (_) => item);
    final delays = this.delays;
    return file == null || delays == null
        ? next
        : next.withDelays(file, delays);
  }

  Map<String, dynamic> toJson() => {
    'volume': volume,
    'speed': speed,
    'item': item.toJson(),
    if (delays case final delays?) 'delays': delays.toJson(),
  };

  static HandoffSettings? decode(Object? value) {
    if (value == null) return null; // Version-1 peers can omit playback intent.
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid playback settings');
    }
    final volume = value['volume'], speed = value['speed'];
    if (volume is! num ||
        !volume.isFinite ||
        volume < 0 ||
        volume > PlaybackPreferences.maxVolume ||
        speed is! num ||
        !speed.isFinite ||
        speed < 0.25 ||
        speed > 2 ||
        value['item'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid playback settings');
    }
    try {
      return HandoffSettings(
        volume: volume.toDouble(),
        speed: speed.toDouble(),
        item: ItemPlaybackPreferences.fromJson(
          value['item'] as Map<String, dynamic>,
        ),
        delays: value['delays'] is Map<String, dynamic>
            ? FileDelays.fromJson(value['delays'])
            : null,
      );
    } catch (_) {
      throw const FormatException('Invalid playback track settings');
    }
  }
}
