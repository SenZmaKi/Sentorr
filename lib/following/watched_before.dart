import 'dart:convert';

import '../shared/state_clock.dart';
import 'episode_number.dart';
import 'season_watch.dart';
import 'watch_place.dart';

/// What was watched before episodes had marks of their own, when only the
/// furthest one reached was saved: everything up to it counts, except in
/// seasons marked unwatched since. It is only converted from old records and
/// never changes; any [EpisodeMark] or season reset made since overrules it.
class WatchedBefore {
  const WatchedBefore({
    required this.reached,
    required this.progress,
    required this.revision,
    required this.at,
    this.seasons = const {},
  });

  /// [reached] in a record that only followed its series. Old versions could
  /// hide real progress that way; see `recoverWatched`.
  static const nothing = (season: 0, episode: 0);

  final EpisodeNumber reached;

  /// Fraction of [reached] watched, 0–1.
  final double progress;
  final int revision;
  final DateTime at;

  /// Seasons marked unwatched, or marked watched again after that.
  final Map<int, SeasonWatch> seasons;

  bool get isEmpty => reached == nothing;

  /// Whether [episode] counts as watched, exactly as it did before.
  bool covers(EpisodeNumber episode) {
    if (isEmpty) return false;
    final through = seasons[episode.season]?.through;
    if (through != null) return episode.episode <= through;
    final order = compareEpisodes(reached, episode);
    return order > 0 ||
        (order == 0 && progress >= WatchPlace.finishedFraction);
  }

  /// No season up to [reached] was marked unwatched.
  bool get unbroken => seasons.entries.every(
    (s) => s.value.through == null || s.key > reached.season,
  );

  /// Where the viewer carries on: in the first season marked unwatched,
  /// else at the furthest episode.
  WatchPlace? get place {
    if (isEmpty) return null;
    for (final season in seasons.keys.toList()..sort()) {
      final through = seasons[season]!.through;
      if (through == null || season > reached.season) continue;
      return WatchPlace(
        (season: season, episode: through),
        1,
        revision: revision,
        at: at,
      );
    }
    return WatchPlace(reached, progress, revision: revision, at: at);
  }

  /// Both as old versions merged them: the furthest episode, and each
  /// season's latest change.
  static WatchedBefore? merge(WatchedBefore? a, WatchedBefore? b) {
    if (a == null || b == null) return a ?? b;
    final order = compareEpisodes(a.reached, b.reached);
    final ahead = order > 0 || (order == 0 && a.progress >= b.progress) ? a : b;
    final time = compareRevision(a.revision, a.at, b.revision, b.at);
    final later = time > 0 || (time == 0 && !a.at.isBefore(b.at)) ? a : b;
    return WatchedBefore(
      reached: ahead.reached,
      progress: ahead.progress,
      revision: later.revision,
      at: later.at,
      seasons: mergeSeasonWatches(a.seasons, b.seasons),
    );
  }

  Map<String, dynamic> toJson() => {
    'season': reached.season,
    'episode': reached.episode,
    'progress': progress,
    if (revision != 0) 'revision': revision,
    'at': at.toUtc().toIso8601String(),
    if (seasons.isNotEmpty)
      'seasons': {
        for (final season in seasons.keys.toList()..sort())
          '$season': seasons[season]!.toJson(),
      },
  };

  static WatchedBefore? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final reached = episodeNumberFromJson(json), at = json['at'];
    final time = at is String ? DateTime.tryParse(at) : null;
    final progress = json['progress'];
    final revision = revisionFromJson(json['revision'], 'watched before');
    if (reached == null ||
        progress is! num ||
        time == null ||
        revision == null) {
      return null;
    }
    return WatchedBefore(
      reached: reached,
      progress: progress.toDouble().clamp(0, 1),
      revision: revision,
      at: time.toLocal(),
      seasons: seasonWatchesFromJson(json['seasons']),
    );
  }

  @override
  String toString() => jsonEncode(toJson());
}
