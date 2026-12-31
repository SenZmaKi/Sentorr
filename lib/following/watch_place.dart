import 'dart:convert';

import '../shared/state_clock.dart';
import 'episode_number.dart';

/// The episode the viewer watched last, which decides what comes next.
class WatchPlace {
  const WatchPlace(
    this.number,
    this.progress, {
    required this.revision,
    required this.at,
    this.again = false,
  });

  /// Where a rewatch chosen by hand starts: before the first episode.
  static const beforeFirst = (season: 1, episode: 0);

  /// Watched this much of an episode, the viewer has seen it; the rest is
  /// mostly credits.
  static const finishedFraction = .9;

  final EpisodeNumber number;

  /// Fraction of the episode watched this time, 0–1.
  final double progress;
  final int revision;
  final DateTime at;

  /// The episode had been watched before, so the ones after it are watched
  /// again too rather than skipped.
  final bool again;

  bool get finished => progress >= finishedFraction;

  WatchPlace copyWith({required int revision}) =>
      WatchPlace(number, progress, again: again, revision: revision, at: at);

  /// The later of both, whichever way round they are given.
  static WatchPlace? latest(WatchPlace? a, WatchPlace? b) {
    if (a == null || b == null) return a ?? b;
    var order = compareRevision(a.revision, a.at, b.revision, b.at);
    if (order == 0) {
      order = jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson()));
    }
    return order >= 0 ? a : b;
  }

  Map<String, dynamic> toJson() => {
    'season': number.season,
    'episode': number.episode,
    'progress': progress,
    if (again) 'again': true,
    if (revision != 0) 'revision': revision,
    'at': at.toUtc().toIso8601String(),
  };

  static WatchPlace? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final number = episodeNumberFromJson(json), at = json['at'];
    final time = at is String ? DateTime.tryParse(at) : null;
    final progress = json['progress'];
    final revision = revisionFromJson(json['revision'], 'watch place');
    if (number == null ||
        progress is! num ||
        time == null ||
        revision == null) {
      return null;
    }
    return WatchPlace(
      number,
      progress.toDouble().clamp(0, 1),
      again: json['again'] == true,
      revision: revision,
      at: time.toLocal(),
    );
  }
}
