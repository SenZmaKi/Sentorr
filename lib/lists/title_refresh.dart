import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import 'notifier.dart';

final _log = Logger('sentorr.lists');

/// Renews what the lists saved about their titles, so a poster or name
/// added later shows up. Many titles share a request.
final listedTitleRefreshProvider = Provider(ListedTitleRefresh.new);

class ListedTitleRefresh {
  ListedTitleRefresh(this._ref);
  final Ref _ref;

  static const interval = Duration(days: 1);
  static const _batch = 50;

  DateTime? _last;

  /// Does nothing when it ran within [interval].
  Future<void> run() async {
    final last = _last;
    if (last != null && DateTime.now().difference(last) < interval) return;
    final ids = [for (final e in _ref.read(watchListsProvider)) e.id];
    if (ids.isEmpty) return;
    try {
      final fresh = <String, ImdbTitle>{};
      for (var i = 0; i < ids.length; i += _batch) {
        final titles = await _ref
            .read(imdbRepositoryProvider)
            .getTitles(ids.skip(i).take(_batch).toList());
        for (final t in titles) {
          fresh[t.id] = t;
        }
        if (!_ref.mounted) return;
      }
      await _ref.read(watchListsProvider.notifier).refreshTitles(fresh);
      _last = DateTime.now();
    } catch (error, stack) {
      _log.warning('Could not refresh listed titles', error, stack);
    }
  }
}
