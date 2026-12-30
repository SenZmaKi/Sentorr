import '../shared/state_clock.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../player/models.dart';
import '../watching/notifier.dart';
import 'latest_episode.dart';
import 'models.dart';
import 'recovery.dart';
import 'repository.dart';
import 'marking.dart';
import 'snapshot.dart';

final _log = Logger('sentorr.following');

final followedSeriesRepositoryProvider = Provider<FollowedSeriesRepository>(
  (ref) => throw StateError(
    'Bootstrap must override followedSeriesRepositoryProvider',
  ),
);
final initialFollowedSeriesProvider = Provider<List<FollowedSeries>>(
  (ref) =>
      throw StateError('Bootstrap must override initialFollowedSeriesProvider'),
);

/// Series the viewer is watching, most recently watched first. Watching an
/// episode follows its series; new episodes are looked for in these.
final followedSeriesProvider =
    NotifierProvider<FollowedSeriesNotifier, List<FollowedSeries>>(
      FollowedSeriesNotifier.new,
    );

class FollowedSeriesNotifier extends Notifier<List<FollowedSeries>> {
  late FollowedSeriesRepository _repository;

  late StateClock _clock;
  bool _dirty = false;
  int _saveGeneration = 0;

  /// The latest records, readable after disposal; see [_commit].
  List<FollowedSeries> _series = const [];

  @override
  List<FollowedSeries> build() {
    _clock = ref.read(stateClockProvider);
    _repository = ref.watch(followedSeriesRepositoryProvider);
    _series = ref.watch(initialFollowedSeriesProvider);
    _clock.observe([_repository.clock]);
    _observe(snapshot);
    return _series;
  }

  /// Notes that [item] is at [position] of [duration]; anything but a
  /// series episode is ignored.
  Future<void> record(
    PlaybackItem item, {
    required Duration position,
    required Duration duration,
  }) {
    final at = FollowedSeries.numberOf(item);
    if (at == null || duration <= Duration.zero) return Future.value();
    final fraction = (position.inMilliseconds / duration.inMilliseconds).clamp(
      0.0,
      1.0,
    );
    final now = DateTime.now();
    final known = _series.where((s) => s.id == item.series!.id).firstOrNull;
    final FollowedSeries next;
    // Sampling a series does not start it.
    if ((known == null || known.manual) &&
        position < WatchHistoryNotifier.minimumWatched) {
      return Future.value();
    }
    if (known != null) {
      final order = compareEpisodes(at, known.reached);
      final reset = known.seasonWatches[at.season]?.through;
      final advancesReset =
          reset != null &&
          at.episode > reset &&
          fraction >= FollowedSeries.caughtUpFraction;
      if (!advancesReset &&
          (order < 0 || (order == 0 && fraction <= known.progress))) {
        return Future.value();
      }
      next = known.watched(at, fraction, now, revision: _clock.next());
      if (identical(next, known)) return Future.value();
    } else {
      next = FollowedSeries(
        series: item.series!,
        reached: at,
        progress: fraction,
        watchedAt: now,
        revision: _clock.next(),
      );
      _log.info('Following ${item.series!.title} (${next.id})');
    }
    return _commit([next, ..._without(next.id)]);
  }

  /// Notes that the viewer was told [episodeId] of [seriesId] aired.
  Future<void> markNotified(String seriesId, String episodeId) {
    _log.info('Notified of $episodeId for $seriesId');
    final now = DateTime.now();
    return _commit([
      for (final s in _series)
        s.id == seriesId
            ? s.notifiedOf(episodeId, now, revision: _clock.next())
            : s,
    ]);
  }

  final _followIntents = <String, int>{};

  /// Follows [series] without watching it: only episodes after the latest
  /// aired one are new. Nothing is marked watched.
  Future<void> follow(ImdbTitle series) async {
    final intent = _followIntents.update(
      series.id,
      (n) => n + 1,
      ifAbsent: () => 1,
    );
    if (_series.any((s) => s.id == series.id)) return;
    final latest = await latestEpisode(
      ref.read(imdbRepositoryProvider),
      series.id,
    );
    if (!ref.mounted ||
        _followIntents[series.id] != intent ||
        _series.any((s) => s.id == series.id)) {
      return;
    }
    _log.info('Following ${series.title} (${series.id}) from its page');
    final now = DateTime.now();
    final record = FollowedSeries(
      series: latest?.series ?? series,
      reached: FollowedSeries.notStarted,
      progress: 0,
      watchedAt: now,
      baseline: latest?.number ?? (season: 1, episode: 0),
      baselineAt: now,
      revision: _clock.next(),
      notified: latest?.episode.title.id,
      notifiedAt: latest == null ? null : now,
    );
    // Watched before it was removed and followed again.
    await _commit([
      ..._recover([record]),
      ..._series,
    ]);
  }

  /// Marks [series] seen up to [through], e.g. a season the viewer watched
  /// elsewhere. Never moves a record back.
  Future<void> markWatched(ImdbTitle series, EpisodeNumber through) {
    final next = markedWatched(
      _find(series.id),
      series,
      through,
      DateTime.now(),
      _clock.next,
    );
    if (next == null) return Future.value();
    _log.info(
      'Marked ${series.title} (${series.id}) watched through '
      'S${through.season}E${through.episode}',
    );
    return _commit([next, ..._without(series.id)]);
  }

  /// Marks the whole series seen, cancelling explicit season resets for sync.
  Future<void> markAllWatched(ImdbTitle series, EpisodeNumber? through) {
    final next = markedAllWatched(
      _find(series.id),
      series,
      through,
      DateTime.now(),
      _clock.next,
    );
    if (next == null) return Future.value();
    return _commit([next, ..._without(series.id)]);
  }

  /// Clears only [season], retaining the furthest episode and other seasons.
  Future<void> unmarkSeason(String seriesId, int season) {
    final next = unmarkedSeason(
      _find(seriesId),
      season,
      DateTime.now(),
      _clock.next,
    );
    if (next == null) return Future.value();
    return _commit([next, ..._without(seriesId)]);
  }

  FollowedSeries? _find(String seriesId) =>
      _series.where((s) => s.id == seriesId).firstOrNull;

  Future<void> setNotify(String seriesId, bool on) => _change(
    seriesId,
    (s) => s.copyWith(
      notify: on,
      notifyAt: DateTime.now(),
      notifyRevision: _clock.next(),
    ),
  );

  /// [on] null returns the series to the settings default.
  Future<void> setAutoDownload(String seriesId, bool? on) => _change(
    seriesId,
    (s) => s.copyWith(autoDownload: on, resetAutoDownload: on == null),
  );

  Future<void> _change(
    String seriesId,
    FollowedSeries Function(FollowedSeries) change,
  ) => _commit([for (final s in _series) s.id == seriesId ? change(s) : s]);

  /// Stops looking for new episodes of [seriesId] until it is watched again.
  Future<void> unfollow(String seriesId) {
    _followIntents.update(seriesId, (n) => n + 1, ifAbsent: () => 1);
    _log.info('Unfollowing $seriesId');
    _repository.removals[seriesId] = DateTime.now();
    _repository.removalRevisions[seriesId] = _clock.next();
    return _commit(_without(seriesId));
  }

  /// Forgets what was watched of [seriesId] but keeps following it, as if
  /// it had only been followed: episodes already out are no news. Its watch
  /// history is removed separately, and first.
  Future<void> forgetProgress(String seriesId) {
    final known = _find(seriesId);
    if (known == null || known.manual) return Future.value();
    _log.info('Forgetting the progress of $seriesId');
    final now = DateTime.now();
    // As an unfollow, so other devices drop the progress too.
    _repository.removals[seriesId] = now;
    _repository.removalRevisions[seriesId] = _clock.next();
    return _commit([
      FollowedSeries(
        series: known.series,
        reached: FollowedSeries.notStarted,
        progress: 0,
        watchedAt: now,
        baseline: known.newAfter,
        baselineAt: known.newSince,
        notified: known.notified,
        notifiedAt: known.notifiedAt,
        notifiedRevision: known.notifiedRevision,
        notify: known.notify,
        notifyAt: known.notifyAt,
        notifyRevision: known.notifyRevision,
        autoDownload: known.autoDownload,
        revision: _clock.next(),
      ),
      ..._without(seriesId),
    ]);
  }

  /// Everything another device needs to match this one.
  FollowedSnapshot get snapshot => FollowedSnapshot(
    _series,
    Map.of(_repository.removals),
    Map.of(_repository.removalRevisions),
  );

  /// Folds in [incoming] from another device; see
  /// [FollowedSnapshot.merge]. Nothing is saved when it changes nothing.
  Future<void> merge(FollowedSnapshot incoming) {
    _observe(incoming);
    final current = snapshot;
    final folded = current.merge(incoming);
    final merged = FollowedSnapshot(
      _recover(folded.series),
      folded.removals,
      folded.removalRevisions,
    );
    if (merged.matches(current)) {
      return _dirty ? _commit(_series) : Future.value();
    }
    _log.info('Merged ${incoming.series.length} followed series from a device');
    _repository.removals = merged.removals;
    _repository.removalRevisions = merged.removalRevisions;
    return _commit(merged.series);
  }

  /// Older devices and backups may hold a series as only followed although
  /// its episodes are in the watch history, which is merged first.
  List<FollowedSeries> _recover(List<FollowedSeries> series) =>
      recoverWatched(series, ref.read(watchHistoryProvider));

  void _observe(FollowedSnapshot value) => _clock.observe([
    ...value.removalRevisions.values,
    for (final s in value.series) ...[
      s.revision,
      s.notifyRevision,
      s.notifiedRevision,
      ...s.seasonWatches.values.map((watch) => watch.revision),
    ],
  ]);

  List<FollowedSeries> _without(String seriesId) => [
    for (final s in _series)
      if (s.id != seriesId) s,
  ];

  Future<void> _commit(List<FollowedSeries> next) async {
    final generation = ++_saveGeneration;
    _dirty = true;
    final series = _series = List<FollowedSeries>.unmodifiable(next);
    // The player saves its last position as the app shuts down, which may
    // come after this notifier is disposed; the file still gets it.
    if (ref.mounted) state = series;
    _repository.clock = _clock.current;
    await _repository.save(series);
    if (generation == _saveGeneration) _dirty = false;
  }
}

/// [seriesId]'s record, or null when it is not followed.
final followedProvider = Provider.family<FollowedSeries?, String>(
  (ref, seriesId) => ref.watch(
    followedSeriesProvider.select(
      (all) => all.where((s) => s.id == seriesId).firstOrNull,
    ),
  ),
);
