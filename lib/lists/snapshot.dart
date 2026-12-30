import 'dart:convert';
import 'dart:math';

import '../shared/state_clock.dart';
import 'models.dart';

/// Every title on the viewer's lists, removals included, as one device
/// holds them; merging two gives every device the same lists.
class ListsSnapshot {
  const ListsSnapshot(this.entries);

  /// Most recently changed first.
  final List<ListEntry> entries;

  /// Each title keeps its latest change from either side, removals
  /// included, and every rewatch from both.
  ListsSnapshot merge(ListsSnapshot other) {
    final latest = <String, ListEntry>{};
    for (final e in [...entries, ...other.entries]) {
      final held = latest[e.id];
      if (held == null) {
        latest[e.id] = e;
        continue;
      }
      final winner = compareListEntries(e, held) > 0 ? e : held;
      latest[e.id] = winner.copyWith(
        countedRewatches: max(e.countedRewatches, held.countedRewatches),
        rewatchedAt: {...e.rewatchedAt, ...held.rewatchedAt},
      );
    }
    return ListsSnapshot.of(latest.values);
  }

  /// [values] newest first. Removals stay for good: they are few and small,
  /// and forgetting one lets a device or backup away for long bring the
  /// title back.
  static ListsSnapshot of(Iterable<ListEntry> values) =>
      ListsSnapshot(values.toList()..sort((a, b) => compareListEntries(b, a)));

  /// Whether [other] holds the same records.
  bool matches(ListsSnapshot other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  Map<String, dynamic> toJson() => {
    'entries': [for (final e in entries) e.toJson()],
  };

  /// Skips what is not a record, so one bad one costs nothing else.
  static ListsSnapshot fromJson(Object? json) {
    final entries = json is Map<String, dynamic> ? json['entries'] : null;
    return ListsSnapshot.of([
      if (entries is List) ...entries.map(ListEntry.fromJson).nonNulls,
    ]);
  }
}

/// Total ordering, including a deterministic winner for revision ties.
int compareListEntries(ListEntry a, ListEntry b) {
  final time = compareRevision(
    a.revision,
    a.updatedAt,
    b.revision,
    b.updatedAt,
  );
  if (time != 0) return time;
  final id = a.id.compareTo(b.id);
  if (id != 0) return id;
  // The same change, one with refreshed facts: keep the one with a poster.
  final poster =
      (a.title.poster == null ? 0 : 1) - (b.title.poster == null ? 0 : 1);
  return poster != 0
      ? poster
      : jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson()));
}
