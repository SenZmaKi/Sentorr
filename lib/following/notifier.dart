import '../shared/state_clock.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/models.dart';
import '../player/models.dart';
import '../watching/models.dart';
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

  /// Notes that [item] is at [position] of [duration]; movies are ignored.
  Future<void> record(
    PlaybackItem item, {
    required Duration position,
    required Duration duration,
  }) {
    final series = item.series;
    if (series == null || duration <= Duration.zero) return Future.value();
    final known = _find(series.id);
    final next = played(
      known,
      item,
      position,
      (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1),
      DateTime.now(),
      _clock.next,
      history: _history,
    );
    if (next != null && known == null) {
      _log.info('Following ${series.title} (${series.id})');
    }
    return _replace(next);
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

  /// Marks [episodes] of [series] watched or not, by hand.
  Future<void> mark(
    ImdbTitle series,
    Iterable<EpisodeRef> episodes, {
    required bool watched,
  }) {
    _log.info(
      'Marking ${episodes.length} episodes of ${series.title} (${series.id}) '
      '${watched ? 'watched' : 'unwatched'}',
    );
    return _replace(
      markedEpisodes(
        _find(series.id),
        series,
        episodes,
        DateTime.now(),
        _clock.next,
        watched: watched,
      ),
    );
  }

  /// Marks [episodes], all that are out so far, watched. A rewatch ends.
  Future<void> markAllWatched(
    ImdbTitle series,
    Iterable<EpisodeRef> episodes,
  ) {
    _log.info('Marking all of ${series.title} (${series.id}) watched');
    return _replace(
      markedAll(
        _find(series.id),
        series,
        episodes,
        DateTime.now(),
        _clock.next,
      ),
    );
  }

  /// Marks [seasons] of [seriesId] unwatched, every one the viewer got to
  /// when null; the others stay as they are.
  Future<void> unmarkSeasons(String seriesId, [Iterable<int>? seasons]) {
    final known = _find(seriesId);
    _log.info('Marking seasons of $seriesId unwatched: ${seasons ?? 'all'}');
    return _replace(
      unmarkedSeasons(
        known,
        seasons ?? [for (var s = 0; s <= (known?.reached.season ?? 0); s++) s],
        DateTime.now(),
        _clock.next,
      ),
    );
  }

  /// Offers [seriesId] from its first episode again, as the viewer chose to
  /// rewatch it. One already rewatching carries on unless [restart].
  Future<void> startRewatch(String seriesId, {required bool restart}) =>
      _replace(
        rewatchedFromStart(
          _find(seriesId),
          DateTime.now(),
          _clock.next,
          restart: restart,
        ),
      );

  /// Undoes [startRewatch] while nothing was watched since.
  Future<void> callOffRewatch(String seriesId) => _replace(
    rewatchCalledOff(_find(seriesId), DateTime.now(), _clock.next),
  );

  Future<void> _replace(FollowedSeries? next) =>
      next == null ? Future.value() : _commit([next, ..._without(next.id)]);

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
      recoverWatched(series, _history);

  /// Empty once disposed; see [_commit].
  List<WatchEntry> get _history =>
      ref.mounted ? ref.read(watchHistoryProvider) : const [];

  void _observe(FollowedSnapshot value) => _clock.observe([
    ...value.removalRevisions.values,
    for (final s in value.series) ...s.revisions,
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
