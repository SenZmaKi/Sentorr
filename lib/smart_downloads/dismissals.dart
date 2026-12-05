import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';

final smartDownloadsStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).smartDownloadsFile),
);

/// Items the viewer removed from smart downloads, by IMDb id, so they are
/// not picked again. Loaded on first use.
class SmartDismissals {
  SmartDismissals(this._store);
  final JsonFileStore _store;
  Future<Set<String>>? _ids;

  /// Most recent last; older ones are forgotten past this many.
  static const capacity = 500;

  /// Shared by concurrent callers, so a dismissal added during the first
  /// read is not lost to a second copy of the set.
  Future<Set<String>> load() => _ids ??= _read();

  Future<Set<String>> _read() async {
    try {
      final ids = (await _store.read())?['dismissed'];
      return {if (ids is List) ...ids.whereType<String>()};
    } catch (_) {
      _ids = null;
      rethrow;
    }
  }

  Future<void> add(String id) async {
    final ids = await load();
    ids
      ..remove(id)
      ..add(id);
    while (ids.length > capacity) {
      ids.remove(ids.first);
    }
    await _store.write({
      'version': 1,
      'dismissed': [...ids],
    });
  }
}

final smartDismissalsProvider = Provider<SmartDismissals>(
  (ref) => SmartDismissals(ref.watch(smartDownloadsStoreProvider)),
);
