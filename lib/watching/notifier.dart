import 'dart:math' show max;

import '../shared/state_clock.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../player/models.dart';
import '../settings/streaming_settings.dart';
import '../following/models.dart';
import '../backup/watch_backup.dart';
import '../torrents/models.dart';
import 'history_log.dart';
import 'models.dart';
import 'repository.dart';

final _log = Logger('sentorr.watching');

final watchHistoryRepositoryProvider = Provider<WatchHistoryRepository>(
  (ref) => throw StateError(
    'Bootstrap must override watchHistoryRepositoryProvider',
  ),
);
final initialWatchHistoryProvider = Provider<List<WatchEntry>>(
  (ref) =>
      throw StateError('Bootstrap must override initialWatchHistoryProvider'),
);

/// Where the viewer stopped in each movie and episode, newest first.
/// Finished items stay, marked finished, as a record of what was watched.
final watchHistoryProvider =
    NotifierProvider<WatchHistoryNotifier, List<WatchEntry>>(
      WatchHistoryNotifier.new,
    );

class WatchHistoryNotifier extends Notifier<List<WatchEntry>> {
  /// An item opened for less than this was sampled, not started.
  static const minimumWatched = Duration(seconds: 30);

  late WatchHistoryRepository _repository;

  late StateClock _clock;
  bool _dirty = false;
  int _saveGeneration = 0;

  /// The latest entries, readable after disposal; see [_commit].
  List<WatchEntry> _entries = const [];

  @override
  List<WatchEntry> build() {
    _clock = ref.read(stateClockProvider);
    _repository = ref.watch(watchHistoryRepositoryProvider);
    _entries = ref.watch(initialWatchHistoryProvider);
    _clock.observe([_repository.clock]);
    _observe(snapshot);
    return _entries;
  }

  /// Notes that [item] is at [position] of [duration], streamed from
  /// [release]. Without one, the torrent noted earlier stays.
  Future<void> record(
    PlaybackItem item, {
    required Duration position,
    required Duration duration,
    TorrentRelease? release,
  }) {
    if (duration <= Duration.zero) return Future.value();
    final previous = _entries.where((e) => e.id == item.id).firstOrNull;
    final now = DateTime.now();
    final afresh =
        previous == null || _rewatches(previous, position, duration, now);
    final entry = WatchEntry.of(
      item,
      position: position,
      duration: duration,
      at: now,
      release: release ?? previous?.release,
      revision: _clock.next(),
      since: afresh
          ? max(now.millisecondsSinceEpoch, (previous?.since ?? 0) + 1)
          : previous.since,
      earlier: afresh ? previous?.viewings ?? const [] : previous.earlier,
    );
    // Skipping straight to the end of something is not watching it.
    if (afresh && (entry.finished || position < minimumWatched)) {
      return Future.value();
    }
    return _commit([entry, ..._without((e) => e.id == item.id)]);
  }

  /// Whether playing at [position] is another viewing of what [previous] saw
  /// through, not its last minutes: from the first half, or much later.
  static bool _rewatches(
    WatchEntry previous,
    Duration position,
    Duration duration,
    DateTime now,
  ) =>
      previous.seen &&
      (position < duration * .5 ||
          now.difference(previous.updatedAt) > const Duration(hours: 6));

  /// Where [itemId] should resume; null to start from the beginning.
  Duration? resumePoint(
    String itemId, {
    StreamingSettings settings = const StreamingSettings(),
  }) {
    final entry = _entries.where((e) => e.id == itemId).firstOrNull;
    if (entry == null || entry.finished) return null;
    final at = settings.resumePosition(entry.position);
    return at > Duration.zero ? at : null;
  }

  /// The torrent to resume [itemId] from; null when it is finished or none
  /// was noted.
  TorrentRelease? savedRelease(String itemId) {
    final entry = _entries.where((e) => e.id == itemId).firstOrNull;
    return entry == null || entry.finished ? null : entry.release;
  }

  /// Forgets a movie, or every episode of a series, by [WatchEntry.key].
  Future<void> remove(String key) {
    _log.info('Removing $key from watch history');
    _repository.nextEpisodes.removeWhere((k, _) => k.startsWith('$key/'));
    _repository.removals[key] = DateTime.now();
    _repository.removalRevisions[key] = _clock.next();
    return _commit(_without((e) => e.key == key));
  }

  /// Forgets single viewings, by [WatchEntry.viewingKey]; an item's others
  /// stay. Which episodes of a series count as watched is kept apart.
  Future<void> removeViewings(Iterable<String> keys) {
    final gone = keys.toSet();
    _log.info('Removing ${gone.length} viewings from watch history');
    final now = DateTime.now();
    final revision = _clock.next();
    for (final key in gone) {
      _repository.removals[key] = now;
      _repository.removalRevisions[key] = revision;
    }
    return _commit(
      [
        for (final e in _entries)
          if ([
                for (final v in e.viewings)
                  if (!gone.contains(v.viewingKey)) v,
              ]
              case final left when left.isNotEmpty)
            WatchEntry.joined(left, compare: compareWatch),
      ]..sort((a, b) => compareWatch(b, a)),
    );
  }

  /// Everything a backup holds.
  WatchSnapshot get snapshot => WatchSnapshot(
    _entries,
    Map.of(_repository.removals),
    Map.of(_repository.removalRevisions),
    Map.of(_repository.hidden),
  );

  /// Takes titles off Continue watching, by [WatchEntry.key], until they
  /// are watched again. Their progress is kept.
  Future<void> hide(Iterable<String> keys) {
    final revision = _clock.next();
    for (final key in keys) {
      _log.info('Taking $key off Continue watching');
      _repository.hidden[key] = revision;
    }
    return _commit(_entries);
  }

  /// Folds in [incoming], as from a backup; each item keeps its newer
  /// record and what either side removed stays removed. Nothing is saved
  /// when it changes nothing.
  Future<void> merge(WatchSnapshot incoming) {
    _observe(incoming);
    final merged = snapshot.merge(incoming);
    if (merged.matches(snapshot)) {
      return _dirty ? _commit(_entries) : Future.value();
    }
    _repository.removals = merged.removals;
    _repository.removalRevisions = merged.removalRevisions;
    _repository.hidden = merged.hidden;
    return _commit(merged.entries);
  }

  void _observe(WatchSnapshot value) => _clock.observe([
    ...value.entries.map((e) => e.revision),
    ...value.removalRevisions.values,
    ...value.hidden.values,
  ]);

  Future<void> clear() {
    _log.info('Clearing watch history');
    _repository.nextEpisodes.clear();
    final now = DateTime.now();
    final revision = _clock.next();
    for (final e in _entries) {
      _repository.removals[e.key] = now;
      _repository.removalRevisions[e.key] = revision;
    }
    return _commit(const []);
  }

  List<WatchEntry> _without(bool Function(WatchEntry) test) => [
    for (final e in _entries)
      if (!test(e)) e,
  ];

  Future<void> _commit(List<WatchEntry> next) async {
    final generation = ++_saveGeneration;
    _dirty = true;
    final entries = _entries = List<WatchEntry>.unmodifiable(next);
    // The player saves its last position as the app shuts down, which may
    // come after this notifier is disposed; the file still gets it.
    if (ref.mounted) state = entries;
    _repository.clock = _clock.current;
    await _repository.save(entries);
    if (generation == _saveGeneration) _dirty = false;
  }
}

/// Movies still in progress and the episode watched last per series. Choose
/// before filtering completion so older episodes cannot resurface.
final inProgressProvider = Provider<List<WatchEntry>>(
  (ref) => inProgressEntries(ref.watch(watchHistoryProvider)),
);

/// Shared selection for shelves and per-title resume subscriptions;
/// [entries] are newest first.
List<WatchEntry> inProgressEntries(List<WatchEntry> entries) {
  final seen = <String>{};
  return [
    for (final e in entries)
      if (seen.add(e.key) &&
          !e.finished &&
          (!e.isEpisode || e.progress < FollowedSeries.caughtUpFraction))
        e,
  ];
}
