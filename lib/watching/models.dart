import '../imdb/models.dart';
import '../shared/state_clock.dart';
import '../library/models.dart';
import '../player/models.dart';
import '../torrents/models.dart';
import 'title_codec.dart';

/// How far the viewer got through one movie or episode, and when they watched
/// it before.
class WatchEntry {
  const WatchEntry({
    required this.title,
    this.series,
    this.season,
    this.episode,
    required this.position,
    required this.duration,
    required this.updatedAt,
    this.release,
    this.revision = 0,
    this.since = 0,
    this.earlier = const [],
  });

  factory WatchEntry.of(
    PlaybackItem item, {
    required Duration position,
    required Duration duration,
    DateTime? at,
    TorrentRelease? release,
    int revision = 0,
    int since = 0,
    List<WatchEntry> earlier = const [],
  }) => WatchEntry(
    title: item.title,
    series: item.series,
    season: item.season,
    episode: item.episode,
    position: position,
    duration: duration,
    updatedAt: at ?? DateTime.now(),
    release: release,
    revision: revision,
    since: since,
    earlier: earlier,
  );

  /// One item's [viewings], in any order, as its entry: the latest, with the
  /// others behind it.
  factory WatchEntry.joined(
    Iterable<WatchEntry> viewings, {
    required int Function(WatchEntry a, WatchEntry b) compare,
  }) {
    final sorted = [...viewings]..sort((a, b) => compare(b, a));
    return sorted.first._with(
      earlier: [for (final e in sorted.skip(1)) e._with(earlier: const [])],
    );
  }

  /// Past this much of the runtime the rest is usually credits.
  static const finishedFraction = .93;

  /// The movie, or the episode's own title record.
  final ImdbTitle title;
  final ImdbTitle? series;
  final int? season, episode;
  final Duration position, duration;
  final DateTime updatedAt;
  final int revision;

  /// When this viewing began, in milliseconds since the epoch: what tells it
  /// from others of the same item, on every device. Zero when not noted.
  final int since;

  /// Viewings seen through before this one, latest first, each without any
  /// of its own. What resumes and what was watched last is this entry's alone.
  final List<WatchEntry> earlier;

  /// The torrent last streamed for this item, so resuming skips the search.
  final TorrentRelease? release;

  String get id => title.id;

  /// Episodes of one series share a key, so they resume as one show.
  String get key => series?.id ?? title.id;

  bool get isEpisode => series != null;

  /// Fraction watched, 0–1.
  double get progress => duration <= Duration.zero
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1);

  bool get finished => progress >= finishedFraction;

  Duration get remaining => duration - position;

  /// Names one viewing of the item, as [id] names them all.
  String get viewingKey => '$id@$since';

  /// This viewing and those before it, each knowing the ones before it.
  List<WatchEntry> get viewings => [
    this,
    for (final (i, e) in earlier.indexed)
      e._with(earlier: earlier.sublist(i + 1)),
  ];

  /// Whether the viewer had already seen it.
  bool get again => earlier.isNotEmpty;

  WatchEntry _with({required List<WatchEntry> earlier}) => WatchEntry(
    title: title,
    series: series,
    season: season,
    episode: episode,
    position: position,
    duration: duration,
    updatedAt: updatedAt,
    release: release,
    revision: revision,
    since: since,
    earlier: earlier,
  );

  PlaybackItem get item => PlaybackItem(
    title: title,
    series: series,
    season: season,
    episode: episode,
  );

  Map<String, dynamic> toJson() => {
    'title': titleToJson(title),
    if (series != null) 'series': titleToJson(series!),
    'season': season,
    'episode': episode,
    ..._viewingJson(),
    if (earlier.isNotEmpty)
      'earlier': [for (final e in earlier) e._viewingJson()],
    if (release != null) 'release': releaseToJson(release!),
  };

  Map<String, dynamic> _viewingJson() => {
    'positionMs': position.inMilliseconds,
    'durationMs': duration.inMilliseconds,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    if (revision != 0) 'revision': revision,
    if (since != 0) 'since': since,
  };

  /// Null when [json] is not an entry, so one bad record is skipped.
  static WatchEntry? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final title = titleFromJson(json['title']);
    final position = json['positionMs'], duration = json['durationMs'];
    final at = DateTime.tryParse(json['updatedAt'] as String? ?? '');
    if (title == null || position is! int || duration is! int || at == null) {
      return null;
    }
    final revision = revisionFromJson(json['revision'], 'watch entry');
    if (revision == null) return null;
    final since = json['since'], earlier = json['earlier'];
    return WatchEntry(
      title: title,
      series: titleFromJson(json['series']),
      season: json['season'] as int?,
      episode: json['episode'] as int?,
      position: Duration(milliseconds: position),
      duration: Duration(milliseconds: duration),
      updatedAt: at.toLocal(),
      release: releaseFromJson(json['release']),
      revision: revision,
      since: since is int ? since : 0,
      earlier: [
        if (earlier is List)
          for (final viewing in earlier)
            if (viewing is Map<String, dynamic>)
              // Saved without the item they are all of.
              ?WatchEntry.fromJson({
                for (final key in const [
                  'title',
                  'series',
                  'season',
                  'episode',
                ])
                  key: json[key],
                ...viewing,
              }),
      ],
    );
  }
}
