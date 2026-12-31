import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../following/latest_episode.dart';
import '../following/models.dart';
import '../following/notifier.dart';
import '../imdb/models.dart';
import '../player/models.dart';
import '../shared/state_clock.dart';
import '../watching/models.dart';
import '../watching/notifier.dart';
import '../watching/title_codec.dart';
import 'models.dart';
import 'repository.dart';
import 'series_standing.dart';
import 'snapshot.dart';
import 'completed_episodes.dart';

final _log = Logger('sentorr.lists');

final watchListsRepositoryProvider = Provider<WatchListsRepository>(
  (ref) =>
      throw StateError('Bootstrap must override watchListsRepositoryProvider'),
);
final initialWatchListsProvider = Provider<List<ListEntry>>(
  (ref) =>
      throw StateError('Bootstrap must override initialWatchListsProvider'),
);

/// The titles on the viewer's lists, most recently changed first.
final watchListsProvider =
    NotifierProvider<WatchListsNotifier, List<ListEntry>>(
      WatchListsNotifier.new,
    );

class WatchListsNotifier extends Notifier<List<ListEntry>> {
  late WatchListsRepository _repository;
  late StateClock _clock;
  bool _dirty = false;
  int _saveGeneration = 0;

  /// Removals included, readable after disposal; see [_commit].
  List<ListEntry> _entries = const [];

  @override
  List<ListEntry> build() {
    _clock = ref.read(stateClockProvider);
    _repository = ref.watch(watchListsRepositoryProvider);
    _entries = ref.watch(initialWatchListsProvider);
    _clock.observe([_repository.clock, ..._entries.map((e) => e.revision)]);
    return _live(_entries);
  }

  WatchStatus? statusOf(String id) =>
      _entries.where((e) => e.id == id).firstOrNull?.status;

  /// Puts [title] on [status]'s list; null takes it off every list. A
  /// series put on Watching before any of it was watched is looked for new
  /// episodes from the latest one aired. Completed marks all aired seasons
  /// watched and clears any explicit season resets.
  final _intents = <String, int>{};

  Future<void> set(ImdbTitle title, WatchStatus? status) async {
    // Chosen by hand while it plays: progress no longer moves it.
    _opened.remove(title.id);
    final intent = _intents.update(title.id, (n) => n + 1, ifAbsent: () => 1);
    if (status == WatchStatus.completed && title.canHaveEpisodes == true) {
      final List<EpisodeRef> aired;
      try {
        aired = await airedRefs(ref.read(imdbRepositoryProvider), title.id);
      } catch (error, stack) {
        // Menus call this unawaited; the list stays as it was.
        _log.warning(
          'Could not complete ${title.title} (${title.id}): its aired '
          'episodes are unknown',
          error,
          stack,
        );
        return;
      }
      if (!ref.mounted || _intents[title.id] != intent) return;
      await ref
          .read(followedSeriesProvider.notifier)
          .markAllWatched(title, aired);
    }
    if (!ref.mounted || _intents[title.id] != intent) return;
    final held = statusOf(title.id);
    await _set(title, status);
    if (title.canHaveEpisodes == true && status != held) {
      final following = ref.read(followedSeriesProvider.notifier);
      if (status == WatchStatus.rewatching) {
        // One set aside partway through a rewatch carries on.
        await following.startRewatch(
          title.id,
          restart: held == null || held == WatchStatus.completed,
        );
      } else if (held == WatchStatus.rewatching &&
          status == WatchStatus.watching) {
        await following.callOffRewatch(title.id);
      }
    }
    if (status == WatchStatus.watching && title.canHaveEpisodes == true) {
      try {
        await ref.read(followedSeriesProvider.notifier).follow(title);
      } catch (error, stack) {
        // The list change stands; followSetupProvider tries again.
        _log.warning(
          'Could not look for new episodes of ${title.title} (${title.id})',
          error,
          stack,
        );
      }
    }
  }

  Future<void> _set(
    ImdbTitle title,
    WatchStatus? status, {
    bool rewatched = false,
  }) {
    final held = _entries.where((e) => e.id == title.id).firstOrNull;
    // Choosing the same list again retries a save that failed.
    if (held?.status == status) {
      return _dirty ? _commit(_entries) : Future.value();
    }
    _log.info('${title.title} (${title.id}) now ${status?.name ?? 'unlisted'}');
    final entry = ListEntry(
      title: title,
      status: status,
      updatedAt: DateTime.now(),
      revision: _clock.next(),
      rewatches: held?.countedRewatches ?? 0,
      rewatchedAt: {
        ...?held?.rewatchedAt,
        if (rewatched) DateTime.now().toUtc(),
      },
    );
    return _commit([entry, ..._entries.where((e) => e.id != title.id)]);
  }

  /// Lists each title moves to once its playback counts as watching,
  /// decided as it opens: replaying something completed is a rewatch,
  /// unless it is an episode newer than any seen.
  final _opened = <String, ({WatchStatus status, DateTime at})>{};

  /// Episodes whose series was checked for being finished, so progress
  /// saves do not ask IMDb again.
  final _checked = <String, bool>{};

  /// Notes that [item] opened in the player; [record] applies it.
  void started(PlaybackItem item) {
    final target = item.series ?? item.title;
    final status = statusOf(target.id);
    _opened[target.id] = (
      at: DateTime.now(),
      status: switch (status) {
        WatchStatus.watching || WatchStatus.rewatching => status!,
        WatchStatus.completed when !_newEpisode(item) => WatchStatus.rewatching,
        _ => WatchStatus.watching,
      },
    );
  }

  bool _newEpisode(PlaybackItem item) {
    final at = FollowedSeries.numberOf(item);
    final followed = ref.read(followedProvider(item.series?.id ?? ''));
    return at != null &&
        followed != null &&
        compareEpisodes(at, followed.reached) > 0;
  }

  /// Notes that [item] is at [position] of [duration]. Past a sample
  /// ([WatchHistoryNotifier.minimumWatched]) it moves to the list chosen
  /// as it opened. Seeing a movie, or the last episode of a series that
  /// has ended, completes it; a rewatch adds to its count.
  Future<void> record(
    PlaybackItem item, {
    required Duration position,
    required Duration duration,
  }) async {
    if (duration <= Duration.zero) return;
    final target = item.series ?? item.title;
    if (position >= WatchHistoryNotifier.minimumWatched) {
      if (_opened.remove(target.id) case final opened?) {
        await _set(target, opened.status);
      }
    }
    final fraction = position.inMilliseconds / duration.inMilliseconds;
    final status = statusOf(target.id);
    final intent = _intents[target.id];
    // A movie completes once Continue watching lets go of it.
    final seen = item.isEpisode
        ? FollowedSeries.caughtUpFraction
        : WatchEntry.finishedFraction;
    if (fraction < seen ||
        (status != WatchStatus.watching && status != WatchStatus.rewatching) ||
        !await _finishes(item)) {
      return;
    }
    // The viewer, or another device, may have moved it meanwhile.
    if (statusOf(target.id) != status || _intents[target.id] != intent) return;
    await _set(
      target,
      WatchStatus.completed,
      rewatched: status == WatchStatus.rewatching,
    );
  }

  /// Whether seeing [item] finishes its title: always for a movie; for an
  /// episode, when it is the latest of a series that has ended.
  Future<bool> _finishes(PlaybackItem item) async {
    final at = FollowedSeries.numberOf(item);
    if (!item.isEpisode) return true;
    try {
      final followed = ref.read(followedProvider(item.series!.id));
      if (followed != null && followed.leftOpen) {
        return await standingOf(ref.read(imdbRepositoryProvider), followed)
            is AllWatched;
      }
      if (at == null) return false;
      if (_checked[item.id] case final cached?) return cached;
      final latest = await latestEpisode(
        ref.read(imdbRepositoryProvider),
        item.series!.id,
      );
      final last = latest?.number;
      return _checked[item.id] =
          latest != null &&
          last != null &&
          hasEnded(latest.series) &&
          compareEpisodes(at, last) >= 0;
    } catch (error, stack) {
      _checked.remove(item.id);
      _log.warning(
        'Could not tell if ${item.label} ends its series',
        error,
        stack,
      );
      return false;
    }
  }

  /// Completes [entry]'s title unless its list changed since [entry].
  Future<void> completeIfUnchanged(ListEntry entry) => _entries.contains(entry)
      ? _set(entry.title, WatchStatus.completed)
      : Future.value();

  /// Replaces the saved facts of listed titles with [fresh] ones, by id.
  /// It is not a change to the lists: their order and revisions stay.
  Future<void> refreshTitles(Map<String, ImdbTitle> fresh) {
    var changed = 0;
    final entries = [
      for (final e in _entries)
        if (fresh[e.id] case final title?
            when !e.removed &&
                jsonEncode(titleToJson(title)) !=
                    jsonEncode(titleToJson(e.title)))
          () {
            changed++;
            return e.copyWith(title: title);
          }()
        else
          e,
    ];
    if (changed == 0) return Future.value();
    _log.info('Refreshed the details of $changed listed titles');
    return _commit(entries);
  }

  /// Everything another device or a backup needs to match this one.
  ListsSnapshot get snapshot => ListsSnapshot(_entries);

  /// Folds in [incoming]; nothing is saved when it changes nothing.
  Future<void> merge(ListsSnapshot incoming) {
    _clock.observe(incoming.entries.map((e) => e.revision));
    final current = snapshot;
    final merged = current.merge(incoming);
    if (merged.matches(current)) {
      return _dirty ? _commit(_entries) : Future.value();
    }
    _log.info('Merged ${incoming.entries.length} list entries');
    // Moved on another device while it plays here.
    _opened.removeWhere(
      (id, opened) => merged.entries.any(
        (e) =>
            e.id == id &&
            e.updatedAt.isAfter(opened.at) &&
            e.status != statusOf(id),
      ),
    );
    return _commit(merged.entries);
  }

  static List<ListEntry> _live(List<ListEntry> entries) =>
      List.unmodifiable(entries.where((e) => !e.removed));

  Future<void> _commit(List<ListEntry> next) async {
    final generation = ++_saveGeneration;
    _dirty = true;
    final entries = _entries = List<ListEntry>.unmodifiable(next);
    // The player may report progress as the app shuts down, after this
    // notifier is disposed; the file still gets it.
    if (ref.mounted) state = _live(entries);
    _repository.clock = _clock.current;
    await _repository.save(entries);
    if (generation == _saveGeneration) _dirty = false;
  }
}

/// [id]'s list, or null when it is on none.
final watchStatusProvider = Provider.family<WatchStatus?, String>(
  (ref, id) => ref.watch(
    watchListsProvider.select(
      (all) => all.where((e) => e.id == id).firstOrNull?.status,
    ),
  ),
);

/// Explicit removals suppress viewing prompts while retaining watched history.
final removedListTitlesProvider = Provider<Set<String>>((ref) {
  ref.watch(watchListsProvider);
  return {
    for (final entry in ref.read(watchListsProvider.notifier).snapshot.entries)
      if (entry.removed) entry.id,
  };
});
