import '../../settings/file_delays.dart';
import '../../settings/picture_settings.dart';
import '../../settings/playback_preferences.dart';
import '../models.dart';
import '../session.dart';
import '../stream/offline_source.dart';

/// What to prepare: [item] from [source], held at [position] with the choices
/// made where it plays now. Volume is not among them, as each device has its
/// own.
class WarmRequest {
  WarmRequest(
    this.item,
    this.source, {
    required this.position,
    this.speed,
    this.tracks,
    this.delays,
    this.picture,
  }) {
    // Anything else would start a torrent, and leave one behind.
    if (source is! PeerFile && source is! LocalFile) {
      throw ArgumentError.value(source, 'source', 'not a file to open');
    }
  }

  final PlaybackItem item;

  /// A paired device's copy, or this one's own finished file.
  final OfflineSource source;
  final Duration position;
  final double? speed;
  final ItemPlaybackPreferences? tracks;
  final FileDelays? delays;
  final TitlePicture? picture;

  bool get hasChoices =>
      speed != null || tracks != null || delays != null || picture != null;

  /// [local] with the choices this brings.
  PlaybackPreferences applyTo(PlaybackPreferences local) {
    var next = local.copyWith(
      speed: speed,
      picture: picture == null
          ? null
          : local.picture.withTitle(item.titleId, picture!),
    );
    if (tracks case final tracks?) {
      next = next.updateItem(item.id, (_) => tracks);
    }
    final file = switch (source) {
      PeerFile(:final fileKey) || LocalFile(:final fileKey) => fileKey,
      _ => null,
    };
    return file == null || delays == null
        ? next
        : next.withDelays(file, delays!);
  }

  /// Whether what is open for this serves [next] too, wherever it starts.
  bool covers(WarmRequest next) =>
      item.id == next.item.id &&
      _same(source, next.source) &&
      speed == next.speed &&
      delays == next.delays &&
      picture == next.picture &&
      '${tracks?.toJson()}' == '${next.tracks?.toJson()}';

  /// Whether [session] opens this item from this source.
  bool opens(PlayerSession session) =>
      session.current?.id == item.id &&
      session.torrents[item.id] == null &&
      _same(source, session.sourceFor(item.id));
}

bool _same(OfflineSource a, OfflineSource? b) => switch ((a, b)) {
  (final PeerFile a, final PeerFile b) =>
    a.url == b.url && a.captionData == b.captionData,
  (final LocalFile a, final LocalFile b) => a.path == b.path,
  _ => false,
};
