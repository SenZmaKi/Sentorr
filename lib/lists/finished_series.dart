import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../following/notifier.dart';
import 'models.dart';
import 'notifier.dart';
import 'series_standing.dart';

final _log = Logger('sentorr.lists');

/// Completes watched series that turned out to have ended, e.g. once IMDb
/// says so or after a finale watched offline.
final finishedSeriesProvider = Provider(FinishedSeries.new);

class FinishedSeries {
  FinishedSeries(this._ref);
  final Ref _ref;

  /// A list chosen since the last episode was seen stands.
  Future<void> check() async {
    for (final entry in _ref.read(watchListsProvider)) {
      if (entry.status != WatchStatus.watching ||
          entry.title.canHaveEpisodes != true) {
        continue;
      }
      final followed = _ref.read(followedProvider(entry.id));
      if (followed == null || followed.revision <= entry.revision) continue;
      try {
        final standing = await standingOf(
          _ref.read(imdbRepositoryProvider),
          followed,
        );
        if (!_ref.mounted) return;
        if (!sawTheEnd(standing, followed)) continue;
        _log.info('${entry.title.title} (${entry.id}) has ended and was seen');
        await _ref.read(watchListsProvider.notifier).completeIfUnchanged(entry);
      } catch (error, stack) {
        _log.warning(
          'Could not tell if ${entry.id} was finished',
          error,
          stack,
        );
      }
      if (!_ref.mounted) return;
    }
  }
}
