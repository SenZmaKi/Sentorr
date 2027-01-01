import '../../collections/models.dart';
import '../../imdb/models.dart';
import '../../player/models.dart';
import '../../player/stream/offline_source.dart';
import '../../player/warm/warm_request.dart';
import '../../settings/file_delays.dart';
import '../../settings/picture_settings.dart';
import '../../settings/playback_preferences.dart';
import '../../watching/title_codec.dart';
import '../item_codec.dart';
import '../payload.dart';
import '../session/session_reader.dart';
import '../session/shared_session.dart';

typedef MoveCaption = ({String data, String? title});

/// Everything another device needs to go on with what plays here. The volume
/// is left out: it belongs to the room.
class MoveOffer {
  const MoveOffer({
    required this.media,
    required this.anchor,
    required this.duration,
    this.holder,
    this.speed = 1,
    this.tracks = const ItemPlaybackPreferences(),
    this.delays,
    this.picture,
    this.queue,
    this.caption,
  });

  final PeerMedia media;

  /// On the clock of the device that plays it.
  final PositionAnchor anchor;
  final Duration duration;

  /// The device that has the bytes, when it is not the one that plays them.
  final String? holder;
  final double speed;
  final ItemPlaybackPreferences tracks;
  final FileDelays? delays;
  final TitlePicture? picture;

  /// Null while it is still being put together.
  final PlayQueue? queue;

  /// Captions only this device has a file of.
  final MoveCaption? caption;

  PlaybackItem get item => media.item;

  /// To open it from [source], held at [position].
  WarmRequest request(OfflineSource source, Duration position) {
    final file = switch (source) {
      LocalFile(:final fileKey) => fileKey,
      _ => null,
    };
    return WarmRequest(
      item,
      source,
      position: position,
      speed: speed,
      tracks: tracks,
      picture: picture,
      // They correct one file, and another copy may not need it.
      delays: file == null || file == media.fileKey ? delays : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'media': media.toJson(),
    'anchor': {
      'positionMs': anchor.position.inMilliseconds,
      'rate': anchor.rate,
      'atUs': anchor.at.inMicroseconds,
    },
    'durationMs': duration.inMilliseconds,
    'holder': ?holder,
    'speed': speed,
    'tracks': tracks.toJson(),
    'delays': ?delays?.toJson(),
    'picture': ?picture?.toJson(),
    if (queue case final queue?) 'queue': _queueToJson(queue),
    if (caption case final caption?)
      'caption': {'data': caption.data, 'title': caption.title},
  };

  /// Null when it cannot be played from.
  static MoveOffer? fromJson(Map<String, dynamic> json) {
    final media = PeerMedia.fromJson(json['media']);
    if (media == null) return null;
    if (json
        case {
          'anchor': {
            'positionMs': final int position,
            'rate': final num rate,
            'atUs': final int at,
          },
          'durationMs': final int duration,
          'speed': final num speed,
          'tracks': final Map<String, dynamic> tracks,
        }
        when position >= 0 && duration > 0 && rate >= 0 && rate.isFinite) {
      if (speed < 0.25 || speed > 2) return null;
      final chosen = ItemPlaybackPreferences.fromJson(tracks);
      return MoveOffer(
        media: media,
        anchor: PositionAnchor(
          position: Duration(milliseconds: position),
          rate: rate.toDouble(),
          at: Duration(microseconds: at),
        ),
        duration: Duration(milliseconds: duration),
        holder: json['holder'] is String ? json['holder'] as String : null,
        speed: speed.toDouble(),
        // Never open a file here because another device named it.
        tracks: chosen.copyWith(subtitle: chosen.subtitle?.portable),
        delays: json['delays'] is Map<String, dynamic>
            ? FileDelays.fromJson(json['delays'])
            : null,
        picture: json['picture'] is Map<String, dynamic>
            ? TitlePicture.fromJson(json['picture'])
            : null,
        queue: _queueFromJson(json['queue'], media.id),
        caption: switch (json['caption']) {
          {'data': final String data} && final c => (
            data: data,
            title: c['title'] is String ? c['title'] as String : null,
          ),
          _ => null,
        },
      );
    }
    return null;
  }
}

Map<String, dynamic> _queueToJson(PlayQueue queue) {
  final window = queueWindow(queue);
  // What was cut off is listed again from its season; the queue leaves out
  // what it has already.
  final cut =
      queue.index - window.index + window.items.length < queue.items.length;
  return {
    'items': [for (final item in window.items) itemToJson(item)],
    'index': window.index,
    'kind': queue.kind.name,
    'nextSeason': ?cut ? window.items.last.season : queue.nextSeason,
    'nextCursor': ?cut ? null : queue.nextCursor,
    if (queue.upcoming case final next? when !cut)
      'upcoming': {
        'title': titleToJson(next.title),
        'season': next.seasonNumber,
        'episode': next.episodeNumber,
        'date': [
          next.releaseDate?.year,
          next.releaseDate?.month,
          next.releaseDate?.day,
        ],
      },
    if (queue.collection case final films?)
      'collection': {
        'id': films.id,
        'name': films.name,
        'titles': [for (final t in films.titles) titleToJson(t)],
        'released': [...films.released],
      },
  };
}

/// Null without a readable queue on the item [id], which then builds its own.
PlayQueue? _queueFromJson(Object? json, String id) {
  if (json case {
    'items': final List<dynamic> raw,
    'index': final int index,
    'kind': final String name,
  }) {
    final items = raw.map(itemFromJson).nonNulls.toList();
    final kind = QueueKind.values.where((k) => k.name == name).firstOrNull;
    if (kind == null ||
        items.length != raw.length ||
        index < 0 ||
        index >= items.length ||
        items[index].id != id) {
      return null;
    }
    final collection = _collectionFromJson(json['collection']);
    return PlayQueue(
      items: items,
      index: index,
      kind: kind == QueueKind.collection && collection == null
          ? QueueKind.recommendations
          : kind,
      collection: kind == QueueKind.collection ? collection : null,
      nextSeason: json['nextSeason'] is int ? json['nextSeason'] as int : null,
      nextCursor: json['nextCursor'] is String
          ? json['nextCursor'] as String
          : null,
      upcoming: _episodeFromJson(json['upcoming']),
    );
  }
  return null;
}

ImdbEpisode? _episodeFromJson(Object? json) {
  if (json is! Map<String, dynamic>) return null;
  final title = titleFromJson(json['title']);
  if (title == null) return null;
  return ImdbEpisode(
    title: title,
    seasonNumber: json['season'] is int ? json['season'] as int : null,
    episodeNumber: json['episode'] is int ? json['episode'] as int : null,
    releaseDate: switch (json['date']) {
      [final int? year, final int? month, final int? day] => ImdbDate(
        year: year,
        month: month,
        day: day,
      ),
      _ => null,
    },
  );
}

MovieCollection? _collectionFromJson(Object? json) => switch (json) {
  {
    'id': final int id,
    'name': final String name,
    'titles': final List<dynamic> titles,
    'released': final List<dynamic> released,
  } =>
    MovieCollection(
      id: id,
      name: name,
      titles: titles.map(titleFromJson).nonNulls.toList(),
      released: released.whereType<String>().toSet(),
    ),
  _ => null,
};
