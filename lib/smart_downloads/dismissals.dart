import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';

final smartDownloadsStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).smartDownloadsFile),
);

/// Items the viewer removed from smart downloads, by IMDb id, and when, so
/// no device picks them again. Devices and backups merge them by union.
class DismissalsSnapshot {
  const DismissalsSnapshot([this.at = const {}]);

  /// Oldest first.
  final Map<String, DateTime> at;

  /// Older ones are forgotten past this many.
  static const capacity = 500;

  static final _id = RegExp(r'^tt\d{1,12}$');

  /// Every dismissal of either side, each at its latest time.
  DismissalsSnapshot merge(DismissalsSnapshot other) {
    final all = {...at};
    other.at.forEach((id, time) {
      final held = all[id];
      if (held == null || time.isAfter(held)) all[id] = time;
    });
    return of(all);
  }

  /// The newest [capacity] of [at], oldest first.
  static DismissalsSnapshot of(Map<String, DateTime> at) {
    final sorted = at.entries.toList()
      ..sort((a, b) {
        final time = a.value.compareTo(b.value);
        return time != 0 ? time : a.key.compareTo(b.key);
      });
    return DismissalsSnapshot({
      for (final e in sorted.skip(max(0, sorted.length - capacity)))
        e.key: e.value,
    });
  }

  DateTime? get latest => at.isEmpty ? null : at.values.last;

  /// Whether [other] holds the same records.
  bool matches(DismissalsSnapshot other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());

  Map<String, dynamic> toJson() => {
    'dismissed': [
      for (final e in at.entries)
        {'id': e.key, 'at': e.value.toUtc().toIso8601String()},
    ],
  };

  /// Skips what is not a record. Bare ids, saved before dismissals synced,
  /// count as the oldest, in their order.
  static DismissalsSnapshot fromJson(Object? json) {
    final list = json is Map<String, dynamic> ? json['dismissed'] : null;
    final at = <String, DateTime>{};
    if (list is List) {
      for (final (i, e) in list.indexed) {
        if (e is String && _id.hasMatch(e)) {
          at[e] = DateTime.fromMillisecondsSinceEpoch(i, isUtc: true);
        } else if (e is Map<String, dynamic> &&
            e['id'] is String &&
            _id.hasMatch(e['id'] as String) &&
            e['at'] is String) {
          final time = DateTime.tryParse(e['at'] as String);
          if (time != null) at[e['id'] as String] = time.toUtc();
        }
      }
    }
    return of(at);
  }
}

/// The viewer's dismissals as saved on this device. Loaded on first use.
class SmartDismissals {
  SmartDismissals(this._store, {this.onChanged});
  final JsonFileStore Function() _store;

  /// Told after each change is saved, so paired devices and backups hear.
  final void Function()? onChanged;

  Future<void>? _loading;
  Future<void> _tail = Future.value();
  DismissalsSnapshot _snapshot = const DismissalsSnapshot();

  static const capacity = DismissalsSnapshot.capacity;

  /// What is known so far; empty until loaded.
  DismissalsSnapshot get snapshot => _snapshot;

  /// The ids, oldest first, once loaded and after changes already asked for.
  Future<Set<String>> load() async {
    await _load();
    await _tail;
    return _snapshot.at.keys.toSet();
  }

  /// Shared by concurrent callers, so a dismissal added during the first
  /// read is not lost to a second copy.
  Future<void> _load() => _loading ??= () async {
    try {
      _snapshot = DismissalsSnapshot.fromJson(await _store().read());
    } catch (_) {
      _loading = null;
      rethrow;
    }
    // Paired devices and backups hear of what they may have missed.
    if (_snapshot.at.isNotEmpty) onChanged?.call();
  }();

  Future<void> add(String id) => _update(() {
    // Strictly after the latest, so the order holds within a clock tick.
    var now = DateTime.now().toUtc();
    final latest = _snapshot.latest;
    if (latest != null && !now.isAfter(latest)) {
      now = latest.add(const Duration(microseconds: 1));
    }
    return DismissalsSnapshot({id: now});
  });

  /// Adds another device's or a backup's dismissals.
  Future<void> merge(DismissalsSnapshot other) =>
      other.at.isEmpty ? Future.value() : _update(() => other);

  Future<void> _update(DismissalsSnapshot Function() change) {
    final result = _tail.then((_) async {
      await _load();
      final next = _snapshot.merge(change());
      if (next.matches(_snapshot)) return;
      await _store().write({'version': 2, ...next.toJson()});
      _snapshot = next;
      onChanged?.call();
    });
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Bumped as dismissals change, for sync and backups to listen to.
final smartDismissalsRevisionProvider =
    NotifierProvider<DismissalsRevision, int>(DismissalsRevision.new);

class DismissalsRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final smartDismissalsProvider = Provider<SmartDismissals>(
  (ref) => SmartDismissals(
    () => ref.read(smartDownloadsStoreProvider),
    onChanged: () {
      if (ref.mounted) {
        ref.read(smartDismissalsRevisionProvider.notifier).bump();
      }
    },
  ),
);
