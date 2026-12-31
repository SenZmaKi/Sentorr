import '../player/models.dart';
import '../watching/title_codec.dart';

Map<String, dynamic> itemToJson(PlaybackItem item) => {
  'title': titleToJson(item.title),
  if (item.series case final s?) 'series': titleToJson(s),
  'season': item.season,
  'episode': item.episode,
};

/// Null when [json] is not a movie or episode.
PlaybackItem? itemFromJson(Object? json) {
  if (json is! Map<String, dynamic>) return null;
  final title = titleFromJson(json['title']);
  if (title == null) return null;
  return PlaybackItem(
    title: title,
    series: titleFromJson(json['series']),
    season: json['season'] is int ? json['season'] as int : null,
    episode: json['episode'] is int ? json['episode'] as int : null,
  );
}
