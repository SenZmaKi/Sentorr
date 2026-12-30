import '../imdb/models.dart';
import '../shared/state_clock.dart';
import '../player/models.dart';
import '../watching/models.dart';
import '../watching/title_codec.dart';
import 'season_watch.dart';

/// An episode's place in its series.
typedef EpisodeNumber = ({int season, int episode});

/// Orders episodes by season, then by number.
int compareEpisodes(EpisodeNumber a, EpisodeNumber b) =>
    a.season != b.season ? a.season - b.season : a.episode - b.episode;

/// A series the viewer has started or asked to hear about, and how far into
/// it they are. Unlike the watch history, finishing an episode keeps it here.
///
/// Watching and following are kept apart: [reached], [progress] and
/// [seasonWatches] say only what was watched; [baseline] says only from
/// where new episodes are news.
class FollowedSeries {
  const FollowedSeries({
    required this.series,
    required this.reached,
    required this.progress,
    required this.watchedAt,
    this.notified,
    this.notifiedAt,
    this.notify = true,
    this.notifyAt,
    this.autoDownload,
    this.baseline,
    this.baselineAt,
    this.versions = const [],
    this.revision = 0,
    this.notifyRevision = 0,
    this.notifiedRevision = 0,
    this.seasonWatches = const {},
  });

  /// Watched this much of an episode, the viewer has seen it; the rest is
  /// mostly credits.
  static const caughtUpFraction = .9;

  /// [reached] before any episode was watched; every episode comes after it.
  static const notStarted = (season: 0, episode: 0);

  final ImdbTitle series;

  /// The furthest episode the viewer has watched any of; [notStarted] for a
  /// series only followed.
  final EpisodeNumber reached;

  /// Fraction of [reached] watched, 0–1.
  final double progress;

  /// When the viewer last watched [reached], or followed the series.
  final DateTime watchedAt;

  /// The episode the viewer was last told aired, by IMDb id.
  final String? notified;

  /// When [notified] was set, so a synced device keeps the latest.
  final DateTime? notifiedAt;

  /// Tell the viewer when a new episode airs.
  final bool notify;

  /// When the viewer last switched [notify], so a synced device keeps the
  /// latest choice.
  final DateTime? notifyAt;

  /// Download new episodes on their own; null follows the settings default.
  final bool? autoDownload;

  /// The latest episode out when the viewer followed the series from its
  /// page: only later ones are new. It never counts as watched.
  final EpisodeNumber? baseline;

  /// When [baseline] was set.
  final DateTime? baselineAt;

  /// Followed from its page, with nothing watched yet.
  bool get manual => reached == notStarted;

  /// New episodes are the ones after this: the furthest watched or, when
  /// that is further, the [baseline].
  EpisodeNumber get newAfter => switch (baseline) {
    final b? when compareEpisodes(b, reached) > 0 => b,
    _ => reached,
  };

  /// When the viewer last knew of everything up to [newAfter].
  DateTime get newSince =>
      newAfter == reached ? watchedAt : baselineAt ?? watchedAt;

  /// Original contributions retained until a tombstone can filter them.
  /// Flattened and deduplicated by the merge; local playback acknowledges
  /// the merged state and starts a new contribution.
  final List<FollowedSeries> versions;
  final int revision, notifyRevision, notifiedRevision;
  final Map<int, SeasonWatch> seasonWatches;

  String get id => series.id;

  /// Whether the viewer has seen [episode] or something after it.
  bool seen(EpisodeNumber episode) {
    final through = seasonWatches[episode.season]?.through;
    if (through != null) return episode.episode <= through;
    final order = compareEpisodes(reached, episode);
    return order > 0 || (order == 0 && progress >= caughtUpFraction);
  }

  /// This record after the viewer watched [fraction] of episode [at];
  /// itself when an earlier episode was rewatched.
  FollowedSeries watched(
    EpisodeNumber at,
    double fraction,
    DateTime now, {
    int? revision,
  }) {
    final order = compareEpisodes(at, reached);
    final through = seasonWatches[at.season]?.through;
    final completed = fraction >= caughtUpFraction;
    final advancesReset = through != null && completed && at.episode > through;
    if (advancesReset) {
      return copyWith(
        reached: order < 0 ? null : at,
        progress: order < 0 ? null : fraction,
        watchedAt: now,
        revision: revision,
        seasonWatches: {
          ...seasonWatches,
          at.season: SeasonWatch(at.episode, revision ?? this.revision, now),
        },
      );
    }
    if (order < 0) return this;
    return copyWith(
      reached: at,
      progress: order == 0 && progress > fraction ? progress : fraction,
      watchedAt: now,
      revision: revision,
    );
  }

  FollowedSeries notifiedOf(String episodeId, DateTime now, {int? revision}) =>
      copyWith(
        notified: episodeId,
        notifiedAt: now,
        notifiedRevision: revision,
      );

  FollowedSeries copyWith({
    EpisodeNumber? reached,
    double? progress,
    DateTime? watchedAt,
    String? notified,
    DateTime? notifiedAt,
    bool? notify,
    DateTime? notifyAt,
    bool? autoDownload,
    bool resetAutoDownload = false,
    EpisodeNumber? baseline,
    DateTime? baselineAt,
    List<FollowedSeries>? versions,
    Map<int, SeasonWatch>? seasonWatches,
    int? revision,
    notifyRevision,
    notifiedRevision,
  }) => FollowedSeries(
    series: series,
    reached: reached ?? this.reached,
    progress: progress ?? this.progress,
    watchedAt: watchedAt ?? this.watchedAt,
    notified: notified ?? this.notified,
    notifiedAt: notifiedAt ?? this.notifiedAt,
    notify: notify ?? this.notify,
    notifyAt: notifyAt ?? this.notifyAt,
    autoDownload: resetAutoDownload ? null : autoDownload ?? this.autoDownload,
    baseline: baseline ?? this.baseline,
    baselineAt: baselineAt ?? this.baselineAt,
    revision: revision ?? this.revision,
    notifyRevision: notifyRevision ?? this.notifyRevision,
    notifiedRevision: notifiedRevision ?? this.notifiedRevision,
    seasonWatches: seasonWatches ?? this.seasonWatches,
    versions:
        versions ??
        (reached != null ||
                progress != null ||
                watchedAt != null ||
                seasonWatches != null
            ? const []
            : [
                for (final v in this.versions)
                  v.copyWith(
                    notified: notified,
                    notifiedAt: notifiedAt,
                    notify: notify,
                    notifyAt: notifyAt,
                    autoDownload: autoDownload,
                    resetAutoDownload: resetAutoDownload,
                    notifyRevision: notifyRevision,
                    notifiedRevision: notifiedRevision,
                  ),
              ]),
  );

  /// [item]'s episode number, or null when it is not a numbered episode.
  static EpisodeNumber? numberOf(PlaybackItem item) =>
      item.series != null && item.season != null && item.episode != null
      ? (season: item.season!, episode: item.episode!)
      : null;

  /// The furthest episode of each series in [entries].
  static List<FollowedSeries> fromHistory(List<WatchEntry> entries) {
    final found = <String, FollowedSeries>{};
    for (final e in entries) {
      final at = numberOf(e.item);
      if (at == null) continue;
      final known = found[e.key];
      found[e.key] = known == null
          ? FollowedSeries(
              series: e.series!,
              reached: at,
              progress: e.progress,
              watchedAt: e.updatedAt,
              revision: e.revision,
            )
          : compareEpisodes(at, known.reached) > 0
          ? known.watched(at, e.progress, e.updatedAt, revision: e.revision)
          : known;
    }
    return [...found.values]
      ..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
  }

  Map<String, dynamic> toJson() => {
    'series': titleToJson(series),
    // A series only followed keeps the shape it had before watching and
    // following were kept apart: its baseline in the episode's place,
    // marked manual.
    'season': (manual ? newAfter : reached).season,
    'episode': (manual ? newAfter : reached).episode,
    'progress': manual ? 1 : progress,
    'watchedAt': watchedAt.toUtc().toIso8601String(),
    'notified': notified,
    if (notifiedAt != null) 'notifiedAt': notifiedAt!.toUtc().toIso8601String(),
    'notify': notify,
    if (notifyAt != null) 'notifyAt': notifyAt!.toUtc().toIso8601String(),
    'autoDownload': autoDownload,
    'manual': manual,
    if (baseline case final b? when !manual)
      'baseline': {'season': b.season, 'episode': b.episode},
    if (baselineAt case final at?) 'baselineAt': at.toUtc().toIso8601String(),
    if (seasonWatches.isNotEmpty)
      'seasonWatches': {
        for (final season in seasonWatches.keys.toList()..sort())
          '$season': seasonWatches[season]!.toJson(),
      },
    if (revision != 0) 'revision': revision,
    if (notifyRevision != 0) 'notifyRevision': notifyRevision,
    if (notifiedRevision != 0) 'notifiedRevision': notifiedRevision,
    if (versions.isNotEmpty)
      'versions': [
        for (final v in versions) v.toJson()..remove('autoDownload'),
      ],
  };

  /// Null when [json] is not a record, so one bad record is skipped; bad
  /// optional fields fall back to their defaults.
  static FollowedSeries? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final series = titleFromJson(json['series']);
    final season = json['season'], episode = json['episode'];
    final progress = json['progress'];
    final watchedAt = _time(json['watchedAt']);
    if (series == null ||
        season is! int ||
        episode is! int ||
        progress is! num ||
        watchedAt == null) {
      return null;
    }
    final revision = revisionFromJson(json['revision'], 'followed series');
    final notifyRevision = revisionFromJson(
      json['notifyRevision'],
      'followed series notification',
    );
    final notifiedRevision = revisionFromJson(
      json['notifiedRevision'],
      'followed series notification',
    );
    if (revision == null ||
        notifyRevision == null ||
        notifiedRevision == null) {
      return null;
    }
    final number = (season: season, episode: episode);
    // What was watched before a series was followed was never in such a
    // record; [recoverWatched] finds it in the watch history.
    final manual = json['manual'] == true;
    final baseline = manual ? number : _episode(json['baseline']);
    return FollowedSeries(
      series: series,
      reached: manual ? notStarted : number,
      progress: manual ? 0 : progress.toDouble().clamp(0, 1),
      baseline: baseline,
      baselineAt: baseline == null
          ? null
          : _time(json['baselineAt']) ?? watchedAt,
      watchedAt: watchedAt,
      notified: json['notified'] is String ? json['notified'] as String : null,
      notifiedAt: _time(json['notifiedAt']),
      notify: json['notify'] != false,
      notifyAt: _time(json['notifyAt']),
      autoDownload: json['autoDownload'] is bool
          ? json['autoDownload'] as bool
          : null,
      seasonWatches: {
        if (json['seasonWatches'] case final Map values)
          for (final entry in values.entries)
            ?int.tryParse(entry.key.toString()): ?SeasonWatch.fromJson(
              entry.value,
            ),
      },
      revision: revision,
      notifyRevision: notifyRevision,
      notifiedRevision: notifiedRevision,
      versions: [
        if (json['versions'] case final List versions)
          for (final v in versions)
            if (v is Map<String, dynamic>)
              ?FollowedSeries.fromJson({...v}..remove('versions')),
      ],
    );
  }
}

EpisodeNumber? _episode(Object? json) => switch (json) {
  {'season': final int season, 'episode': final int episode} => (
    season: season,
    episode: episode,
  ),
  _ => null,
};

DateTime? _time(Object? json) =>
    json is String ? DateTime.tryParse(json)?.toLocal() : null;
