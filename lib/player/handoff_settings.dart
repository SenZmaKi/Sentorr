import '../settings/picture_settings.dart';
import '../settings/playback_preferences.dart';

/// Playback intent for this viewing session, independent of device paths,
/// torrent/cache settings and other titles' saved preferences.
class HandoffSettings {
  const HandoffSettings({
    required this.volume,
    required this.speed,
    required this.item,
    this.picture,
  });
  final double volume, speed;
  final ItemPlaybackPreferences item;

  /// The movie or series' aspect ratio and zoom, which correct the video
  /// itself. How each screen is filled, and deinterlacing, stay its own.
  /// Null from peers that do not send it, which leaves this device's.
  final TitlePicture? picture;

  /// [titleId] is the movie or series [itemId] belongs to.
  PlaybackPreferences applyTo(
    PlaybackPreferences local,
    String itemId, {
    String? titleId,
  }) => local
      .copyWith(
        volume: volume,
        speed: speed,
        picture: picture == null
            ? null
            : local.picture.withTitle(titleId ?? itemId, picture!),
      )
      .updateItem(itemId, (_) => item);

  Map<String, dynamic> toJson() => {
    'volume': volume,
    'speed': speed,
    'item': item.toJson(),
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
      return HandoffSettings(
        volume: volume.toDouble(),
        speed: speed.toDouble(),
        item: ItemPlaybackPreferences.fromJson(
          value['item'] as Map<String, dynamic>,
        ),
        picture: value['picture'] is Map<String, dynamic>
            ? TitlePicture.fromJson(value['picture'])
            : null,
      );
    } catch (_) {
      throw const FormatException('Invalid playback track settings');
    }
  }
}
