import 'dart:convert';

import '../shared/state_clock.dart';

/// A season marked unwatched before episodes had marks of their own, or its
/// later cancellation (null [through]). Only read from old records.
class SeasonWatch {
  const SeasonWatch(this.through, this.revision, this.updatedAt);

  /// Episodes watched since the reset. Null restores implicit progress.
  final int? through;
  final int revision;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'through': through,
    'revision': revision,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  static SeasonWatch? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final updated = value['updatedAt'], through = value['through'];
    final at = updated is String ? DateTime.tryParse(updated) : null;
    if (at == null || (through != null && through is! int)) return null;
    final revision = revisionFromJson(value['revision'], 'season watch');
    if (revision == null) return null;
    return SeasonWatch(through as int?, revision, at);
  }
}

Map<int, SeasonWatch> seasonWatchesFromJson(Object? json) => {
  if (json is Map)
    for (final entry in json.entries)
      ?int.tryParse(entry.key.toString()): ?SeasonWatch.fromJson(entry.value),
};

Map<int, SeasonWatch> mergeSeasonWatches(
  Map<int, SeasonWatch> mine,
  Map<int, SeasonWatch> theirs,
) => {
  for (final season in {...mine.keys, ...theirs.keys})
    season: mine[season] == null
        ? theirs[season]!
        : theirs[season] == null
        ? mine[season]!
        : _latest(mine[season]!, theirs[season]!),
};

SeasonWatch _latest(SeasonWatch mine, SeasonWatch theirs) {
  var order = compareRevision(
    mine.revision,
    mine.updatedAt,
    theirs.revision,
    theirs.updatedAt,
  );
  if (order == 0) {
    order = jsonEncode(mine.toJson()).compareTo(jsonEncode(theirs.toJson()));
  }
  return order > 0 ? mine : theirs;
}
