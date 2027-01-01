import '../../player/models.dart';
import '../../player/queue_builder.dart';
import '../item_codec.dart';

/// Starts something on another device under a session id the asking one
/// chose, so it knows it when it appears.
class PlayOnRequest {
  const PlayOnRequest(this.session, this.request, {this.at});

  final String session;
  final PlayRequest request;

  /// Where the viewer left off; null for its start.
  final Duration? at;

  Map<String, dynamic> toJson() => {
    'session': session,
    ...switch (request) {
      PlayTitle(:final title, :final season) => {
        'item': itemToJson(PlaybackItem(title: title)),
        'season': season,
      },
      PlayEpisode(:final series, :final episode, :final season) => {
        'item': itemToJson(
          PlaybackItem.episode(series, episode, season: season),
        ),
      },
    },
    'atMs': ?at?.inMilliseconds,
  };

  static PlayOnRequest fromJson(Map<String, dynamic> json) {
    final item = itemFromJson(json['item']);
    final session = json['session'], at = json['atMs'];
    if (item == null || session is! String) {
      throw const FormatException('Nothing to play');
    }
    return PlayOnRequest(session, switch (json['season']) {
      final int season when item.series == null => PlayTitle(
        item.title,
        season: season,
      ),
      _ => requestFor(item),
    }, at: at is int && at > 0 ? Duration(milliseconds: at) : null);
  }
}
