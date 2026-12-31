import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';
import 'term.dart';

final _log = Logger('sentorr.search');

final recentSearchesStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).recentSearchesFile),
);

/// Names searched for on this device, latest first. Private: they stay out
/// of sync, backups and logs.
final recentSearchesProvider = NotifierProvider<RecentSearches, List<String>>(
  RecentSearches.new,
);

class RecentSearches extends Notifier<List<String>> {
  static const limit = 8;

  late Future<void> _loaded;

  @override
  List<String> build() {
    _loaded = _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final json = await ref.read(recentSearchesStoreProvider).read();
      final terms = [...?(json?['terms'] as List?)?.whereType<String>()];
      if (ref.mounted && terms.isNotEmpty) state = terms;
    } catch (error) {
      _log.warning('Could not read recent searches: ${error.runtimeType}');
    }
  }

  /// Remembers [typed] once it led somewhere; a pasted link is not a name.
  Future<void> add(String typed) async {
    final term = typed.trim();
    if (term.isEmpty || imdbIdIn(term) != null) return;
    await _loaded;
    if (!ref.mounted || state.firstOrNull == term) return;
    final same = term.toLowerCase();
    state = [
      term,
      ...state.where((t) => t.toLowerCase() != same),
    ].take(limit).toList();
    await _save((store) => store.write({'terms': state}));
  }

  /// Forgets them all, the file's backup included.
  Future<void> clear() async {
    await _loaded;
    if (!ref.mounted) return;
    state = const [];
    await _save((store) => store.delete());
  }

  Future<void> _save(Future<void> Function(JsonFileStore store) change) async {
    try {
      await change(ref.read(recentSearchesStoreProvider));
    } catch (error) {
      _log.warning('Could not save recent searches: ${error.runtimeType}');
    }
  }
}
