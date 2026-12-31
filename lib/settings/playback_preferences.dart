import 'file_delays.dart';
import 'picture_settings.dart';
import 'sound_settings.dart';

/// Stable track descriptions, scoped to a movie or episode. Native IDs alone
/// are unsafe: another release may assign the same ID to a different language.
class TrackPreference {
  const TrackPreference(
    this.id,
    this.title,
    this.language, {
    this.file = false,
    this.path,
  });
  final String id;
  final String? title, language;
  final bool file;

  /// Where a [file] the viewer loaded is kept on this device.
  final String? path;

  /// The same choice without what only this device can open.
  TrackPreference get portable =>
      TrackPreference(id, title, language, file: file);

  bool matches(
    String candidateId,
    String? candidateTitle,
    String? candidateLanguage,
  ) =>
      title == candidateTitle &&
      language == candidateLanguage &&
      (title != null || language != null || id == candidateId);

  /// Null when [json] is not a track, so one malformed entry cannot fail
  /// the whole settings file.
  static TrackPreference? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    if (id is! String) return null;
    String? text(Object? value) => value is String ? value : null;
    return TrackPreference(
      id,
      text(json['title']),
      text(json['language']),
      file: json['file'] == true,
      path: text(json['path']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'language': language,
    'file': file,
    if (path != null) 'path': path,
  };
}

class ItemPlaybackPreferences {
  const ItemPlaybackPreferences({
    this.audio,
    this.subtitle,
    this.captionsEnabled,
  });
  final TrackPreference? audio, subtitle;
  final bool? captionsEnabled;
  ItemPlaybackPreferences copyWith({
    TrackPreference? audio,
    TrackPreference? subtitle,
    bool? captionsEnabled,
  }) => ItemPlaybackPreferences(
    audio: audio ?? this.audio,
    subtitle: subtitle ?? this.subtitle,
    captionsEnabled: captionsEnabled ?? this.captionsEnabled,
  );
  factory ItemPlaybackPreferences.fromJson(Map<String, dynamic> json) =>
      ItemPlaybackPreferences(
        audio: TrackPreference.fromJson(json['audio']),
        subtitle: TrackPreference.fromJson(json['subtitle']),
        captionsEnabled: switch (json['captionsEnabled']) {
          final bool enabled => enabled,
          _ => null,
        },
      );
  Map<String, dynamic> toJson() => {
    'audio': audio?.toJson(),
    'subtitle': subtitle?.toJson(),
    'captionsEnabled': captionsEnabled,
  };
}

class PlaybackPreferences {
  static const maxVolume = 200.0;

  const PlaybackPreferences({
    this.volume = 100,
    this.volumeBeforeMute = 100,
    this.speed = 1,
    this.sound = const SoundSettings(),
    this.items = const {},
    this.delays = const {},
    this.picture = const PictureSettings(),
  });
  final double volume, speed;
  final SoundSettings sound;

  /// The level unmuting goes back to; never 0.
  final double volumeBeforeMute;
  final Map<String, ItemPlaybackPreferences> items;

  /// Track delays by file; see `torrentFileKey`.
  final Map<String, FileDelays> delays;
  final PictureSettings picture;
  PlaybackPreferences copyWith({
    double? volume,
    double? volumeBeforeMute,
    double? speed,
    SoundSettings? sound,
    Map<String, ItemPlaybackPreferences>? items,
    Map<String, FileDelays>? delays,
    PictureSettings? picture,
  }) => PlaybackPreferences(
    volume: volume ?? this.volume,
    volumeBeforeMute: volumeBeforeMute ?? this.volumeBeforeMute,
    speed: speed ?? this.speed,
    sound: sound ?? this.sound,
    items: items ?? this.items,
    delays: delays ?? this.delays,
    picture: picture ?? this.picture,
  );

  PlaybackPreferences withDelays(String file, FileDelays value) =>
      copyWith(delays: value.rememberIn(delays, file));

  PlaybackPreferences updateItem(
    String id,
    ItemPlaybackPreferences Function(ItemPlaybackPreferences) change,
  ) {
    final next = {...items}..remove(id);
    next[id] = change(items[id] ?? const ItemPlaybackPreferences());
    // Bound the settings file while retaining the most recently edited titles.
    while (next.length > 200) {
      next.remove(next.keys.first);
    }
    return copyWith(items: Map.unmodifiable(next));
  }

  factory PlaybackPreferences.fromJson(dynamic value) {
    if (value is! Map<String, dynamic>) return const PlaybackPreferences();
    double number(String key, double fallback, double min, double max) {
      final n = value[key];
      return n is num && n.isFinite ? n.toDouble().clamp(min, max) : fallback;
    }

    return PlaybackPreferences(
      volume: number('volume', 100, 0, maxVolume),
      volumeBeforeMute: number('volumeBeforeMute', 100, 1, maxVolume),
      speed: number('speed', 1, 0.25, 2),
      sound: SoundSettings.fromJson(value['sound']),
      items: {
        if (value['items'] is Map<String, dynamic>)
          for (final entry in (value['items'] as Map<String, dynamic>).entries)
            if (entry.value is Map<String, dynamic>)
              entry.key: ItemPlaybackPreferences.fromJson(entry.value),
      },
      delays: FileDelays.mapFromJson(value['delays']),
      picture: PictureSettings.fromJson(value['picture']),
    );
  }
  Map<String, dynamic> toJson() => {
    'volume': volume,
    'volumeBeforeMute': volumeBeforeMute,
    'speed': speed,
    'sound': sound.toJson(),
    'items': items.map((key, value) => MapEntry(key, value.toJson())),
    'delays': delays.map((key, value) => MapEntry(key, value.toJson())),
    'picture': picture.toJson(),
  };
}
