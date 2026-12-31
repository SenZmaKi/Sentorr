import 'dart:convert';

import 'models.dart';
import '../shared/state_clock.dart';

/// The followed series and which were unfollowed when, as one device holds
/// them; merging two gives every device the same list.
class FollowedSnapshot {
  const FollowedSnapshot(
    this.series,
    this.removals, [
    this.removalRevisions = const {},
  ]);

  /// Most recently watched first.
  final List<FollowedSeries> series;

  /// When each series, by id, was last unfollowed.
  final Map<String, DateTime> removals;
  final Map<String, int> removalRevisions;

  /// How long an unfollow is remembered; a device away for longer may
  /// bring the series back.
  static const removalMemory = Duration(days: 90);

  /// This device's records with [other]'s folded in. Each episode keeps its
  /// latest change, watched or not, and each series the furthest baseline
  /// either follows from and the latest notification choices;
  /// whether it downloads on its own stays this device's. A series stays
  /// unfollowed unless watched or followed again since.
  FollowedSnapshot merge(FollowedSnapshot other) {
    final cutoff = DateTime.now().subtract(removalMemory);
    final removed = <String, DateTime>{};
    final revisions = <String, int>{};
    for (final source in [this, other]) {
      for (final r in source.removals.entries) {
        final revision = source.removalRevisions[r.key] ?? 0;
        if (r.value.isAfter(cutoff) &&
            (!removed.containsKey(r.key) ||
                compareRevision(
                      revision,
                      r.value,
                      revisions[r.key] ?? 0,
                      removed[r.key],
                    ) >
                    0 ||
                (revision == (revisions[r.key] ?? 0) &&
                    r.value.isAfter(removed[r.key]!)))) {
          removed[r.key] = r.value;
          revisions[r.key] = revision;
        }
      }
    }
    bool since(String id, int revision, DateTime at) =>
        !removed.containsKey(id) ||
        compareRevision(revision, at, revisions[id] ?? 0, removed[id]) > 0;

    final local = {for (final s in series) s.id: s};
    final contributions = <String, List<FollowedSeries>>{};
    final marks = <String, WatchMarks>{};
    for (final record in [...series, ...other.series]) {
      marks[record.id] =
          marks[record.id]?.merge(record.marks) ?? record.marks;
      for (final value
          in record.versions.isEmpty ? [record] : record.versions) {
        if (!since(value.id, value.revision, value.watchedAt)) continue;
        // What was watched before the removal goes with it.
        final before = value.before;
        (contributions[value.id] ??= []).add(
          value.bare(
            keepBefore:
                before != null &&
                since(value.id, before.revision, before.at),
          ),
        );
      }
    }
    final kept = [
      for (final MapEntry(key: id, value: values) in contributions.entries)
        mergeFollowedMany(values).copyWith(
          marks: removed.containsKey(id)
              ? marks[id]!.after(revisions[id] ?? 0, removed[id]!)
              : marks[id],
          autoDownload: local[id]?.autoDownload,
          resetAutoDownload: local[id]?.autoDownload == null,
        ),
    ]..sort((a, b) => compareFollowed(b, a));
    return FollowedSnapshot(kept, removed, revisions);
  }

  /// Whether [other] holds the same records and removals.
  bool matches(FollowedSnapshot other) =>
      jsonEncode(canonicalJson()) == jsonEncode(other.canonicalJson());

  Map<String, dynamic> canonicalJson() => {
    ...toJson(),
    'series': [
      for (final s in series.toList()..sort(compareFollowed)) s.toJson(),
    ],
  };

  Map<String, dynamic> toJson() => {
    'series': [for (final s in series) s.toJson()],
    'removed': [
      for (final id in removals.keys.toList()..sort())
        {
          'id': id,
          'at': removals[id]!.toUtc().toIso8601String(),
          if ((removalRevisions[id] ?? 0) != 0)
            'revision': removalRevisions[id]!,
        },
    ],
  };

  /// Skips what is not a record, so one bad one costs nothing else.
  static FollowedSnapshot fromJson(Object? json) {
    final map = json is Map<String, dynamic> ? json : const {};
    final series = map['series'], removed = map['removed'];
    return FollowedSnapshot(
      [
        if (series is List)
          for (final s in series.map(FollowedSeries.fromJson).nonNulls)
            // Merged again from what each device held: before watching and
            // following were kept apart, a baseline could hide real progress.
            s.versions.isEmpty
                ? s
                : mergeFollowedMany([s]).copyWith(
                    autoDownload: s.autoDownload,
                    resetAutoDownload: s.autoDownload == null,
                  ),
      ]..sort((a, b) => compareFollowed(b, a)),
      {
        if (removed is List)
          for (final r in removed)
            if (r case {'id': final String id, 'at': final String at})
              if (DateTime.tryParse(at) case final time?) id: time.toLocal(),
      },
      {
        if (removed is List)
          for (final r in removed)
            if (r case {'id': final String id, 'revision': final int revision})
              id: revision,
      },
    );
  }
}

/// One series as two devices hold it, [mine] keeping its own
/// [FollowedSeries.autoDownload].
FollowedSeries mergeFollowed(FollowedSeries mine, FollowedSeries theirs) =>
    mergeFollowedMany([mine, theirs]).copyWith(
      autoDownload: mine.autoDownload,
      resetAutoDownload: mine.autoDownload == null,
    );

FollowedSeries mergeFollowedMany(Iterable<FollowedSeries> values) {
  final records = <String, FollowedSeries>{};
  var marks = WatchMarks.none;
  for (final record in values) {
    marks = marks.merge(record.marks);
    for (final value in record.versions.isEmpty ? [record] : record.versions) {
      final v = value.bare();
      records[jsonEncode(v.toJson()..remove('autoDownload'))] = v;
    }
  }
  final keys = records.keys.toList()..sort();
  final versions = [
    for (final key in keys) records[key]!.copyWith(resetAutoDownload: true),
  ];
  return versions
      .reduce(_mergeFields)
      .copyWith(
        marks: marks,
        versions: versions.length == 1 ? const [] : versions,
      );
}

FollowedSeries _mergeFields(FollowedSeries mine, FollowedSeries theirs) {
  // The furthest baseline, so a device that followed earlier does not hear
  // about episodes the other already knew of.
  final following = compareBaselines(mine, theirs) >= 0 ? mine : theirs;
  final notifyOrder = compareRevision(
    mine.notifyRevision,
    mine.notifyAt,
    theirs.notifyRevision,
    theirs.notifyAt,
  );
  final notify = notifyOrder < 0 || (notifyOrder == 0 && !theirs.notify)
      ? theirs
      : mine;
  final notified =
      theirs.notified != null &&
          (mine.notified == null ||
              (compareRevision(
                        mine.notifiedRevision,
                        mine.notifiedAt,
                        theirs.notifiedRevision,
                        theirs.notifiedAt,
                      ) <
                      0 ||
                  (compareRevision(
                            mine.notifiedRevision,
                            mine.notifiedAt,
                            theirs.notifiedRevision,
                            theirs.notifiedAt,
                          ) ==
                          0 &&
                      theirs.notified!.compareTo(mine.notified!) > 0)))
      ? theirs
      : mine;
  final fresher = compareFollowed(theirs, mine) > 0 ? theirs : mine;
  return FollowedSeries(
    series: fresher.series,
    before: WatchedBefore.merge(mine.before, theirs.before),
    watchedAt: fresher.watchedAt,
    notified: notified.notified,
    notifiedAt: notified.notifiedAt,
    notify: notify.notify,
    notifyAt: notify.notifyAt,
    autoDownload: mine.autoDownload,
    baseline: following.baseline,
    baselineAt: following.baselineAt,
    revision: fresher.revision,
    notifyRevision: notify.notifyRevision,
    notifiedRevision: notified.notifiedRevision,
  );
}

int compareBaselines(FollowedSeries a, FollowedSeries b) {
  final (mine, theirs) = (a.baseline, b.baseline);
  if (mine == null || theirs == null) {
    return (mine == null ? 0 : 1) - (theirs == null ? 0 : 1);
  }
  final order = compareEpisodes(mine, theirs);
  return order != 0
      ? order
      : (a.baselineAt ?? a.watchedAt).compareTo(b.baselineAt ?? b.watchedAt);
}

int compareFollowed(FollowedSeries a, FollowedSeries b) {
  final time = compareRevision(
    a.revision,
    a.watchedAt,
    b.revision,
    b.watchedAt,
  );
  if (time != 0) return time;
  final left = a.toJson()..remove('autoDownload');
  final right = b.toJson()..remove('autoDownload');
  return jsonEncode(left).compareTo(jsonEncode(right));
}
