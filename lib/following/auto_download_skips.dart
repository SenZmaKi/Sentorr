import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';

final _log = Logger('sentorr.following.skips');

final autoDownloadSkipsStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).autoDownloadSkipsFile),
);

final autoDownloadSkipsProvider = Provider<AutoDownloadSkips>(
  (ref) => AutoDownloadSkips(() => ref.read(autoDownloadSkipsStoreProvider)),
);

/// Episodes the viewer dismissed or cancelled, which auto-download leaves
/// alone until they download them themselves. Saved on this device.
class AutoDownloadSkips {
  AutoDownloadSkips(this._store);
  final JsonFileStore Function() _store;

  /// Older ones are forgotten past this many.
  static const capacity = 1000;

  final _ids = <String>{};
  Future<void>? _loading;
  Future<void> _tail = Future.value();

  /// Known at once after [add], and from disk once [load] completes.
  bool contains(String id) => _ids.contains(id);

  /// Reads what is saved, once; one that can't be read starts afresh.
  Future<void> load() => _loading ??= () async {
    try {
      final json = await _store().read();
      if (json?['skipped'] case final List<dynamic> saved) {
        final added = {..._ids};
        _ids
          ..clear()
          ..addAll(saved.whereType<String>())
          ..addAll(added);
      }
    } on Object catch (error, stack) {
      _log.warning('Could not read skipped episodes', error, stack);
    }
  }();

  Future<void> add(String id) => _change(() => _ids.add(id));

  /// Lets auto-download take [id] again.
  Future<void> remove(String id) async {
    await load();
    if (_ids.contains(id)) await _change(() => _ids.remove(id));
  }

  /// Applies [change] now and saves it. A skip that can't be saved still
  /// holds until the app restarts.
  Future<void> _change(bool Function() change) {
    final before = _loading;
    if (!change() && before != null) return _tail;
    return _tail = _tail.then((_) async {
      await load();
      // Loading may have brought back what was changed before it.
      change();
      while (_ids.length > capacity) {
        _ids.remove(_ids.first);
      }
      try {
        await _store().write({'version': 1, 'skipped': _ids.toList()});
      } on Object catch (error, stack) {
        _log.warning('Could not save skipped episodes', error, stack);
      }
    });
  }
}
