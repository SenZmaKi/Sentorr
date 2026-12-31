import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../following/latest_episode.dart';
import '../following/releases.dart';
import '../following/tracked.dart';
import '../imdb/models.dart';

export '../following/latest_episode.dart' show SeriesUpdate, airDate;
export '../following/releases.dart' show NewRelease;

/// The latest aired episode of one series. Each is looked up on its own, so
/// a slow or failing one holds nothing else back.
final seriesUpdateProvider = FutureProvider.autoDispose
    .family<SeriesUpdate?, String>((ref, id) async {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      try {
        return await latestEpisode(
          ref.watch(imdbRepositoryProvider),
          id,
          cancel: cancel,
        );
      } catch (error, stack) {
        if (!cancel.isCancelled) {
          Logger('sentorr.following')
              .warning('Could not check $id for new episodes', error, stack);
        }
        rethrow;
      }
    });

/// How far the check of every followed series for new episodes is.
class ReleaseCheck {
  const ReleaseCheck({
    this.updates = const {},
    this.failed = const {},
    this.checking = 0,
    this.error,
  });

  /// What was found so far, by series id.
  final Map<String, SeriesUpdate> updates;

  /// Series that could not be checked, by id, and hold nothing older.
  final Map<String, ImdbTitle> failed;

  /// Series still being looked up for the first time.
  final int checking;

  /// The first failure.
  final Object? error;
}

final releaseCheckProvider = Provider<ReleaseCheck>((ref) {
  // Progress changes every few seconds while watching; only a change in
  // which series are watched needs new lookups.
  ref.watch(
    newsSeriesProvider.select((l) => [for (final s in l) s.id].join(',')),
  );
  final updates = <String, SeriesUpdate>{}, failed = <String, ImdbTitle>{};
  var checking = 0;
  Object? error;
  for (final s in ref.read(newsSeriesProvider)) {
    final update = ref.watch(seriesUpdateProvider(s.id));
    if (update.hasValue) {
      if (update.value case final found?) updates[s.id] = found;
    } else if (update.hasError) {
      failed[s.id] = s.series;
      error ??= update.error;
    } else {
      checking++;
    }
  }
  return ReleaseCheck(
    updates: updates,
    failed: failed,
    checking: checking,
    error: error,
  );
});

/// What came out lately for the viewer, one entry per series, newest first:
/// the episodes they have yet to see, for series they were caught up with.
/// Entries appear as each series is checked. An error only when none could
/// be; [releaseCheckProvider] tells a partial answer from a full one.
final newReleasesProvider = Provider<AsyncValue<List<NewRelease>>>((ref) {
  final check = ref.watch(releaseCheckProvider);
  if (check.updates.isEmpty) {
    if (check.checking > 0) return const AsyncLoading();
    if (check.error case final error?) {
      return AsyncError(error, StackTrace.empty);
    }
  }
  return AsyncData(
    [
      for (final s in ref.watch(newsSeriesProvider))
        if (check.updates[s.id] case final update?) ?newReleaseFor(s, update),
    ]..sort((a, b) => b.update.aired.compareTo(a.update.aired)),
  );
});
