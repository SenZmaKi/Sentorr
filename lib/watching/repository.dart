import 'package:logging/logging.dart';

import '../backup/watch_backup.dart';
import '../shared/persistence/json_file_store.dart';
import 'models.dart';
import '../shared/state_clock.dart';

class WatchHistoryRepository {
  WatchHistoryRepository(this.store);
  final JsonFileStore store;
  int clock = 0;
  Map<String, WatchEntry?> nextEpisodes = {};

  /// When each null in [nextEpisodes] (no next aired episode) was confirmed.
  /// Older ones are dropped on [load], so a later season is found again.
  Map<String, DateTime> caughtUpAt = {};
  static const caughtUpExpiry = Duration(days: 7);

  /// When each movie, series or viewing was removed, saved with the entries so a
  /// backup can carry the removals; filled by [load], kept by the notifier.
  Map<String, DateTime> removals = {};
  Map<String, int> removalRevisions = {};

  /// Titles taken off Continue watching; see [WatchSnapshot.hidden].
  Map<String, int> hidden = {};

  /// Newest first.
  Future<List<WatchEntry>> load() async {
    final json = await store.read();
    clock = json?['clock'] is int ? json!['clock'] as int : 0;
    removals = removalsFromJson(json?['removed']);
    removalRevisions = removalRevisionsFromJson(json?['removed']);
    hidden = hiddenFromJson(json?['hidden']);
    final checked = json?['caughtUpAt'];
    final now = DateTime.now();
    caughtUpAt = {
      if (checked is Map<String, dynamic>)
        for (final MapEntry(:key, :value) in checked.entries)
          if (value is String)
            if (DateTime.tryParse(value)?.toLocal() case final at?)
              if (now.difference(at) < caughtUpExpiry) key: at,
    };
    final next = json?['nextEpisodes'];
    nextEpisodes = {};
    if (next is Map<String, dynamic>) {
      for (final MapEntry(:key, :value) in next.entries) {
        if (value == null) {
          if (caughtUpAt.containsKey(key)) nextEpisodes[key] = null;
        } else if (_entry(value) case final entry?) {
          nextEpisodes[key] = entry;
        }
      }
    }
    caughtUpAt.removeWhere((key, _) => !nextEpisodes.containsKey(key));
    final entries = json?['entries'];
    if (entries is! List) return [];
    return [...entries.map(_entry).nonNulls]
      ..sort((a, b) => compareWatch(b, a));
  }

  /// A record with a field of the wrong type is skipped and logged, so one
  /// bad record cannot lose the rest of the history at startup.
  static WatchEntry? _entry(Object? json) {
    try {
      return WatchEntry.fromJson(json);
    } on TypeError catch (error) {
      Logger('sentorr.watching').warning('Skipped invalid watch record', error);
      return null;
    }
  }

  Future<void> save(List<WatchEntry> entries) {
    final now = DateTime.now();
    caughtUpAt.removeWhere(
      (key, _) => !nextEpisodes.containsKey(key) || nextEpisodes[key] != null,
    );
    for (final MapEntry(:key, :value) in nextEpisodes.entries) {
      if (value == null) caughtUpAt.putIfAbsent(key, () => now);
    }
    return store.write({
      'version': 2,
      'clock': clock,
      'nextEpisodes': {
        for (final e in nextEpisodes.entries) e.key: e.value?.toJson(),
      },
      'caughtUpAt': {
        for (final e in caughtUpAt.entries)
          e.key: e.value.toUtc().toIso8601String(),
      },
      'entries': [for (final e in entries) e.toJson()],
      if (hidden.isNotEmpty) 'hidden': hidden,
      if (removals.isNotEmpty)
        'removed': removalsToJson(removals, removalRevisions),
    });
  }
}
