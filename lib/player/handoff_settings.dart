import '../settings/file_delays.dart';
import '../settings/picture_settings.dart';
import '../settings/playback_preferences.dart';

/// Playback intent for this viewing session, independent of device paths,
/// torrent/cache settings and other titles' saved preferences.
class HandoffSettings {
  const HandoffSettings({
    required this.volume,
    required this.speed,
    required this.item,
    this.delays,
    this.picture,
  });
  final double volume, speed;
  final ItemPlaybackPreferences item;

  /// The playing file's; null from a device that does not send them, which
  /// leaves this one's own.
  final FileDelays? delays;

  /// The movie or series' aspect ratio and zoom, which correct the video
  /// itself. How each screen is filled, and deinterlacing, stay its own.
  /// Null from peers that do not send it, which leaves this device's.
  final TitlePicture? picture;

  /// [titleId] is the movie or series [itemId] belongs to, and [file] the
  /// torrent's file that is playing.
  PlaybackPreferences applyTo(
    PlaybackPreferences local,
    String itemId, {
    String? titleId,
    String? file,
  }) {
    final next = local
        .copyWith(
          volume: volume,
          speed: speed,
          picture: picture == null
              ? null
              : local.picture.withTitle(titleId ?? itemId, picture!),
        )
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
    'picture': ?picture?.toJson(),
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
      final item = ItemPlaybackPreferences.fromJson(
        value['item'] as Map<String, dynamic>,
      );
      return HandoffSettings(
        volume: volume.toDouble(),
        speed: speed.toDouble(),
        // Never open a file here because another device named it.
        item: item.copyWith(subtitle: item.subtitle?.portable),
        delays: value['delays'] is Map<String, dynamic>
            ? FileDelays.fromJson(value['delays'])
            : null,
        picture: value['picture'] is Map<String, dynamic>
            ? TitlePicture.fromJson(value['picture'])
            : null,
      );
    } catch (_) {
      throw const FormatException('Invalid playback track settings');
    }
  }
}
