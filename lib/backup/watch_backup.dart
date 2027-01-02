import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals;

import '../watching/models.dart';
import '../shared/state_clock.dart';

/// Thrown for a backup the viewer can act on; the message is shown as is.
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The watch history and what the viewer removed from it. Removals travel
/// with it so a backup restored elsewhere does not bring them back.
class WatchSnapshot {
  const WatchSnapshot(
    this.entries,
    this.removals, [
    this.removalRevisions = const {},
    this.hidden = const {},
  ]);

  /// Newest first.
  final List<WatchEntry> entries;

  /// When each movie or series (by [WatchEntry.key]), or one viewing (by
  /// [WatchEntry.viewingKey]), was last removed.
  final Map<String, DateTime> removals;
  final Map<String, int> removalRevisions;

  /// The revision at which each movie or series was taken off Continue
  /// watching, its progress kept. Watching it again moves past this.
  /// Optional, so versions from before it ignore it.
  final Map<String, int> hidden;

  /// How long a removal is remembered; backups older than this may revive
  /// what it removed.
  static const removalMemory = Duration(days: 90);

  /// Both as one: each viewing of a movie or episode keeps its most recently
  /// updated record, and what either side removed stays removed unless watched again since.
  WatchSnapshot merge(WatchSnapshot other) {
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
    // Each viewing keeps its newest record, whichever side it came from.
    final held = <String, Map<int, WatchEntry>>{};
    for (final e in [...entries, ...other.entries]) {
      for (final v in e.viewings) {
        final viewings = held[v.id] ??= {};
        final known = viewings[v.since];
        if (known == null || compareWatch(v, known) > 0) viewings[v.since] = v;
      }
    }
    bool outlives(WatchEntry e, String id) {
      final at = removed[id];
      return at == null ||
          compareRevision(e.revision, e.updatedAt, revisions[id] ?? 0, at) > 0;
    }

    final kept = [
      for (final viewings in held.values)
        if ([
              for (final v in viewings.values)
                if (outlives(v, v.key) && outlives(v, v.viewingKey)) v,
            ]
            case final left when left.isNotEmpty)
          WatchEntry.joined(left, compare: compareWatch),
    ]..sort((a, b) => compareWatch(b, a));
    return WatchSnapshot(kept, removed, revisions, {
      for (final key in {...hidden.keys, ...other.hidden.keys})
        key: max(hidden[key] ?? 0, other.hidden[key] ?? 0),
    });
  }

  /// Whether [other] holds the same records and removals.
  bool matches(WatchSnapshot other) {
    if (entries.length != other.entries.length ||
        removals.length != other.removals.length ||
        !mapEquals(hidden, other.hidden)) {
      return false;
    }
    final held = {for (final e in other.entries) e.id: jsonEncode(e.toJson())};
    for (final entry in entries) {
      if (held[entry.id] != jsonEncode(entry.toJson())) return false;
    }
    return removals.entries.every(
      (r) =>
          other.removals[r.key] == r.value &&
          (other.removalRevisions[r.key] ?? 0) ==
              (removalRevisions[r.key] ?? 0),
    );
  }
}

/// Watch history as a file: the same JSON in an exported file and in Drive.
abstract final class WatchBackup {
  static const _format = 'sentorr-watch-history';
  static const _version = 2;

  static String encode(WatchSnapshot snapshot, {DateTime? at}) =>
      '${const JsonEncoder.withIndent('  ').convert({'format': _format, 'version': _version, 'exportedAt': (at ?? DateTime.now()).toUtc().toIso8601String(), ...json(snapshot)})}\n';

  /// The history's own fields, to sit inside a larger file.
  static Map<String, dynamic> json(WatchSnapshot snapshot) => {
    'entries': [for (final e in snapshot.entries) e.toJson()],
    'removed': removalsToJson(snapshot.removals, snapshot.removalRevisions),
    if (snapshot.hidden.isNotEmpty) 'hidden': snapshot.hidden,
  };

  /// Throws [BackupException] when [source] is not a Sentorr backup; a bad
  /// entry inside one is skipped, as when loading the history file.
  static WatchSnapshot decode(String source) {
    final Object? parsed;
    try {
      parsed = jsonDecode(source);
    } on FormatException {
      throw const BackupException('That file is not a Sentorr backup.');
    }
    if (parsed is! Map<String, dynamic> || parsed['format'] != _format) {
      throw const BackupException('That file is not a Sentorr backup.');
    }
    final version = parsed['version'];
    if (version is! int || version < 1 || version > _version) {
      throw const BackupException(
        'That backup is from a newer Sentorr. Update the app to restore it.',
      );
    }
    return fromJson(parsed);
  }

  /// Throws [BackupException] when there is no history in [parsed].
  static WatchSnapshot fromJson(Object? parsed) {
    final entries = parsed is Map<String, dynamic> ? parsed['entries'] : null;
    if (entries is! List) {
      throw const BackupException('That backup has no watch history in it.');
    }
    return WatchSnapshot(
      [...entries.map(WatchEntry.fromJson).nonNulls],
      removalsFromJson((parsed as Map<String, dynamic>)['removed']),
      removalRevisionsFromJson(parsed['removed']),
      hiddenFromJson(parsed['hidden']),
    );
  }
}

/// Skips what is not a hidden title.
Map<String, int> hiddenFromJson(Object? json) => {
  if (json is Map<String, dynamic>)
    for (final MapEntry(:key, :value) in json.entries)
      if (value is int && isValidRevision(value)) key: value,
};

List<Map<String, Object>> removalsToJson(
  Map<String, DateTime> removals, [
  Map<String, int> revisions = const {},
]) => [
  for (final r in removals.entries)
    {
      'key': r.key,
      'at': r.value.toUtc().toIso8601String(),
      if ((revisions[r.key] ?? 0) != 0) 'revision': revisions[r.key]!,
    },
];

/// Skips what is not a removal, so one bad record costs nothing else.
Map<String, DateTime> removalsFromJson(Object? json) => {
  if (json is List)
    for (final r in json)
      if (r case {'key': final String key, 'at': final String at})
        if (DateTime.tryParse(at) case final time?) key: time.toLocal(),
};

/// Total ordering, including a deterministic winner for timestamp collisions.
int compareWatch(WatchEntry a, WatchEntry b) {
  final time = compareRevision(
    a.revision,
    a.updatedAt,
    b.revision,
    b.updatedAt,
  );
  if (time != 0) return time;
  final id = a.id.compareTo(b.id);
  return id != 0
      ? id
      : jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson()));
}
