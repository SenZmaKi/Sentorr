import '../imdb/models.dart';
import '../player/models.dart';
import '../shared/state_clock.dart';
import '../watching/title_codec.dart';
import 'episode_number.dart';
import 'season_watch.dart';
import 'watch_marks.dart';
import 'watch_place.dart';
import 'watched_before.dart';

export 'episode_number.dart' show EpisodeNumber, compareEpisodes;
export 'watch_marks.dart' show EpisodeRef, WatchMarks, refOf;
export 'watch_place.dart' show WatchPlace;
export 'watched_before.dart' show WatchedBefore;

/// A series the viewer has started or asked to hear about, and what they
/// have watched of it. Unlike the watch history, finishing an episode keeps
/// it here.
///
/// This is the one place that says which episodes are watched ([watched])
/// and where the viewer is ([place]); `dueEpisodes` and `standingOf` work
/// out from it what comes next. Following is kept apart: [baseline] says
/// only from where new episodes are news.
class FollowedSeries {
  FollowedSeries({
    required this.series,
    required this.watchedAt,
    this.before,
    WatchMarks? marks,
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
  }) : marks = marks ?? WatchMarks.none;

  /// [series] watched up to [reached], as saved before episodes had marks
  /// of their own.
  FollowedSeries.upTo(
    ImdbTitle series,
    EpisodeNumber reached, {
    double progress = 1,
    required DateTime watchedAt,
    int revision = 0,
    String? notified,
  }) : this(
         series: series,
         watchedAt: watchedAt,
         revision: revision,
         notified: notified,
         before: WatchedBefore(
           reached: reached,
           progress: progress,
           revision: revision,
           at: watchedAt,
         ),
       );

  /// Watched this much of an episode, the viewer has seen it.
  static const caughtUpFraction = WatchPlace.finishedFraction;

  /// Comes before every episode.
  static const notStarted = (season: 0, episode: 0);

  final ImdbTitle series;

  /// What each episode was marked, one by one.
  final WatchMarks marks;

  /// What was watched before episodes had marks; [marks] overrule it.
  final WatchedBefore? before;

  /// When the viewer last watched or marked any of it, or followed it.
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

  /// Original contributions retained until a tombstone can filter them,
  /// without [marks], which carry revisions of their own. Flattened and
  /// deduplicated by the merge; a local change acknowledges the merged
  /// state and starts a new contribution.
  final List<FollowedSeries> versions;
  final int revision, notifyRevision, notifiedRevision;

  String get id => series.id;

  /// Whether the viewer has watched an episode. Its own mark decides, or a
  /// later one on its season; else what was watched before there were marks.
  bool watched(String id, {int? season, int? episode}) =>
      marks.watched(id, season: season) ??
      (season != null &&
          episode != null &&
          (before?.covers((season: season, episode: episode)) ?? false));

  bool watchedItem(PlaybackItem item) =>
      watched(item.id, season: item.season, episode: item.episode);

  /// The episode watched last; null before any numbered one was. Specials
  /// can be watched, but have no place in the series' order.
  late final WatchPlace? place = marks.place ?? before?.place;

  /// Whether any of it was marked unwatched, to be watched yet.
  bool get leftOpen => marks.hasUnwatched || before?.unbroken == false;

  /// Followed from its page, with nothing watched yet.
  bool get manual => place == null;

  /// The furthest episode the viewer has watched any of or marked, and
  /// when they first did, as a replay catches them up with nothing. Those
  /// skipped before it are not watched, but are no news either.
  late final ({EpisodeNumber number, DateTime at}) _furthest =
      [
        ?marks.furthest,
        if (marks.place case final p?) (number: p.number, at: p.at),
        if (before case final b?) (number: b.reached, at: b.at),
      ].fold((number: notStarted, at: watchedAt), (a, b) {
        final order = compareEpisodes(a.number, b.number);
        return order > 0 || (order == 0 && a.at.isBefore(b.at)) ? a : b;
      });

  /// [notStarted] for a series only followed.
  EpisodeNumber get reached => _furthest.number;

  /// New episodes are the ones after this: the furthest reached or, when
  /// that is further, the [baseline].
  EpisodeNumber get newAfter => switch (baseline) {
    final b? when compareEpisodes(b, reached) > 0 => b,
    _ => reached,
  };

  /// When the viewer last knew of everything up to [newAfter].
  DateTime get newSince =>
      newAfter == reached ? _furthest.at : baselineAt ?? watchedAt;

  /// This record after the viewer changed what is watched of it.
  FollowedSeries marked(WatchMarks marks, DateTime now, int revision) =>
      copyWith(
        marks: marks,
        watchedAt: now,
        revision: revision,
        versions: const [],
      );

  FollowedSeries notifiedOf(String episodeId, DateTime now, {int? revision}) =>
      copyWith(
        notified: episodeId,
        notifiedAt: now,
        notifiedRevision: revision,
      );

  /// This contribution alone: without [marks], and without [before] when
  /// [keepBefore] is false.
  FollowedSeries bare({bool keepBefore = true}) => copyWith(
    marks: WatchMarks.none,
    dropBefore: !keepBefore,
    versions: const [],
  );

  FollowedSeries copyWith({
    WatchMarks? marks,
    WatchedBefore? before,
    bool dropBefore = false,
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
    int? revision,
    int? notifyRevision,
    int? notifiedRevision,
  }) => FollowedSeries(
    series: series,
    marks: marks ?? this.marks,
    before: dropBefore ? null : before ?? this.before,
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
    versions:
        versions ??
        [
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
        ],
  );

  /// [item]'s episode number, or null when it is not a numbered episode.
  static EpisodeNumber? numberOf(PlaybackItem item) =>
      item.series != null && item.season != null && item.episode != null
      ? (season: item.season!, episode: item.episode!)
      : null;

  /// Every revision in this record, for the clock to pass and to check.
  Iterable<int> get revisions => [
    revision,
    notifyRevision,
    notifiedRevision,
    ...marks.revisions,
    if (before case final b?) ...[
      b.revision,
      for (final season in b.seasons.values) season.revision,
    ],
  ];

  Map<String, dynamic> toJson() => {
    'series': titleToJson(series),
    'watched': {
      ...marks.toJson(),
      if (before != null) 'before': before!.toJson(),
    },
    'watchedAt': watchedAt.toUtc().toIso8601String(),
    'notified': notified,
    if (notifiedAt != null) 'notifiedAt': notifiedAt!.toUtc().toIso8601String(),
    'notify': notify,
    if (notifyAt != null) 'notifyAt': notifyAt!.toUtc().toIso8601String(),
    'autoDownload': autoDownload,
    if (baseline case final b?)
      'baseline': {'season': b.season, 'episode': b.episode},
    if (baselineAt case final at?) 'baselineAt': at.toUtc().toIso8601String(),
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
    final watchedAt = _time(json['watchedAt']);
    final revision = revisionFromJson(json['revision'], 'followed series');
    final notifyRevision = revisionFromJson(
      json['notifyRevision'],
      'followed series notification',
    );
    final notifiedRevision = revisionFromJson(
      json['notifiedRevision'],
      'followed series notification',
    );
    if (series == null ||
        watchedAt == null ||
        revision == null ||
        notifyRevision == null ||
        notifiedRevision == null) {
      return null;
    }
    final watched = json['watched'];
    // From before episodes had marks, or before following and watching were
    // kept apart: one number said how far the viewer was or, in a manual
    // record, which episode was the latest when they followed.
    final old = watched is! Map<String, dynamic>;
    final number = old ? episodeNumberFromJson(json) : null;
    final manual = json['manual'] == true, progress = json['progress'];
    if (old && (number == null || progress is! num)) return null;
    final baseline = old && manual
        ? number
        : episodeNumberFromJson(json['baseline']);
    return FollowedSeries(
      series: series,
      marks: old ? null : WatchMarks.fromJson(watched),
      before: old
          ? WatchedBefore(
              reached: manual ? WatchedBefore.nothing : number!,
              progress: manual ? 0 : (progress as num).toDouble().clamp(0, 1),
              revision: revision,
              at: watchedAt,
              seasons: seasonWatchesFromJson(json['seasonWatches']),
            )
          : WatchedBefore.fromJson(watched['before']),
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

  /// Whether nothing watched in [json] would be skipped by [fromJson].
  static bool isValid(Object? json) {
    if (json is! Map<String, dynamic>) return false;
    final watched = json['watched'];
    return watched is! Map<String, dynamic> ||
        (WatchMarks.isValid(watched) &&
            (watched['before'] == null ||
                WatchedBefore.fromJson(watched['before']) != null));
  }
}

DateTime? _time(Object? json) =>
    json is String ? DateTime.tryParse(json)?.toLocal() : null;
