import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../downloads/background_hold.dart';
import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../library/budget.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../library/planner.dart';
import '../notifications/notification_service.dart';
import '../player/models.dart';
import '../settings/models.dart';
import '../settings/notifier.dart';
import 'auto_download_retries.dart';
import 'auto_download_reviews.dart';
import 'auto_download_skips.dart';
import 'due_episodes.dart';
import 'models.dart';
import 'notifier.dart';
import '../lists/notifier.dart';
import 'tracked.dart';

export 'auto_download_reviews.dart';
export 'auto_download_skips.dart';

final _log = Logger('sentorr.following.downloads');

final autoDownloadsProvider = Provider<AutoDownloads>((ref) {
  final downloads = AutoDownloads(ref);
  ref.onDispose(downloads.dispose);
  return downloads;
});

/// Downloads aired episodes of watched series whose auto-download is on,
/// deletes watched ones past the settings limit, and says when one is
/// ready to watch. Runs only while automatic downloads may.
class AutoDownloads {
  AutoDownloads(this._ref);
  final Ref _ref;
  ProviderSubscription<AsyncValue<List<DownloadItem>>>? _watch;
  final _finished = <String>{};
  Future<void> _tail = Future.value();
  ProviderSubscription<BackgroundHold?>? _hold;
  ProviderSubscription<FollowingSettings>? _settings;
  late final _retries = AutoDownloadRetries((id) => unawaited(check(id)));

  /// Whether a check was skipped while held, so it runs once released.
  bool _missed = false;

  /// Starts telling the viewer about finished automatic downloads.
  void start() {
    // Turning downloads on, or keeping fewer episodes, applies at once.
    _settings ??= _ref.listen(settingsProvider.select((s) => s.following), (
      before,
      now,
    ) {
      if (before?.autoDownload != now.autoDownload ||
          before?.keepEpisodes != now.keepEpisodes) {
        unawaited(checkAll());
      }
    });
    _hold ??= _ref.listen(backgroundHoldProvider, (_, hold) {
      if (hold != null || !_missed) return;
      _missed = false;
      unawaited(checkAll());
    });
    var baseline = true;
    _watch ??= _ref.listen(downloadsProvider, (_, next) {
      final items = next.value;
      if (items == null) return;
      _retries.observe(_ref.read(libraryProvider), {
        for (final d in items) d.id: d,
      });
      for (final d in items) {
        // Ready once on disk, however long it is shared after.
        if (!d.hasFinishedDownloading ||
            d.status == DownloadStatus.cancelled ||
            !_finished.add(d.id)) {
          continue;
        }
        // Ones finished before this run were announced then.
        if (!baseline) {
          unawaited(
            _ready(d).catchError((Object error, StackTrace stack) {
              _log.warning('Could not announce ${d.id} ready', error, stack);
            }),
          );
        }
      }
      baseline = false;
    }, fireImmediately: true);
  }

  /// Whether [series] downloads new episodes, by its switch and settings.
  bool enabledFor(FollowedSeries series) =>
      _ref.read(settingsProvider).following.downloads(series.autoDownload);

  /// Runs every watched series' auto-downloads, one series at a time.
  Future<void> checkAll({bool refresh = false}) => _serial(() async {
    if (_held()) return;
    for (final s in _ref.read(trackedSeriesProvider)) {
      if (_held()) return;
      // One series' failure must not stop the rest.
      try {
        await _run(s, refresh: refresh);
      } catch (error, stack) {
        _log.warning('Auto-download check of ${s.id} failed', error, stack);
      }
    }
  });

  /// Runs [seriesId]'s auto-download now, e.g. as its switch turns on.
  Future<void> check(String seriesId) => _serial(() async {
    if (_held()) return;
    final s = _ref
        .read(trackedSeriesProvider)
        .where((s) => s.id == seriesId)
        .firstOrNull;
    if (s != null) await _run(s, refresh: false);
  });

  Future<void> _run(FollowedSeries series, {required bool refresh}) async {
    // Only a special was watched: there is no telling which are new.
    if (series.newAfter == FollowedSeries.notStarted) return;
    await _ref.read(autoDownloadSkipsProvider).load();
    if (!_eligible(series.id)) return;
    final reviews = _ref.read(autoDownloadReviewsProvider.notifier);
    final cancel = CancelToken();
    void checkIntent() {
      if (!_eligible(series.id)) cancel.cancel('Automatic download disabled');
    }

    final tracking = _ref.listen(
      followedSeriesProvider,
      (_, _) => checkIntent(),
    );
    final lists = _ref.listen(watchListsProvider, (_, _) => checkIntent());
    final settings = _ref.listen(settingsProvider, (_, _) => checkIntent());
    // Paused for playback or mobile data: stop, and run again once free.
    final hold = _ref.listen(backgroundHoldProvider, (_, hold) {
      if (hold == null || cancel.isCancelled) return;
      _missed = true;
      cancel.cancel('Automatic downloads held');
    });
    try {
      final List<PlaybackItem> due;
      try {
        due = await dueEpisodes(
          _ref.read(imdbRepositoryProvider),
          series,
          after: series.newAfter,
          refresh: refresh,
          skip: (item) => _kept(item.id) || reviews.skipped(item.id),
        );
      } catch (error, stack) {
        _log.warning('Could not list episodes of ${series.id}', error, stack);
        return;
      }
      if (!_eligible(series.id) || cancel.isCancelled) return;
      var queued = 0;
      for (final item in due) {
        if (!_eligible(series.id) || cancel.isCancelled) return;
        if (_kept(item.id) || reviews.skipped(item.id)) {
          continue;
        }
        try {
          await _ref
              .read(downloadPlannerProvider)
              .download(item, origin: LibraryOrigin.series, cancel: cancel);
          queued++;
          reviews.remove(item.id);
        } on DownloadBudgetFull catch (error) {
          if (!_eligible(series.id) || cancel.isCancelled) return;
          // The rest wouldn't fit either; the next check tries again.
          _log.info('No room for $item: $error');
          reviews.add(AutoDownloadReview(item, error.message, retry: true));
          break;
        } on DownloadPlanException catch (error) {
          if (!_eligible(series.id) || cancel.isCancelled) return;
          _log.info('$item needs review: $error');
          reviews.add(AutoDownloadReview(item, error.message));
        } catch (error, stack) {
          if (!_eligible(series.id) || cancel.isCancelled) return;
          _log.warning('Auto-download of $item failed', error, stack);
          reviews.add(
            AutoDownloadReview(
              item,
              "Couldn't find a torrent right now.",
              retry: true,
            ),
          );
        }
      }
      if (queued > 0) _log.info('Queued $queued episodes of ${series.id}');
      if (_eligible(series.id) && !cancel.isCancelled) await _trim(series.id);
    } finally {
      tracking.close();
      lists.close();
      settings.close();
      hold.close();
    }
  }

  /// Whether [id] is in the library and not a failed download to retry.
  bool _kept(String id) {
    final entry = _ref.read(libraryProvider.notifier).entry(id);
    if (entry == null) return false;
    final download = _ref
        .read(downloadsProvider)
        .value
        ?.where((d) => d.id == entry.downloadId)
        .firstOrNull;
    return !_retries.due(entry, download);
  }

  bool _held() {
    if (!_ref.mounted || _ref.read(backgroundHoldProvider) == null) {
      return false;
    }
    _missed = true;
    return true;
  }

  bool _eligible(String id) =>
      _ref.mounted &&
      _ref.read(trackedSeriesProvider).any((s) => s.id == id && enabledFor(s));

  /// Deletes [seriesId]'s oldest watched automatic downloads past the
  /// limit. Unwatched ones stay whatever the limit, or the next check
  /// would download them again.
  Future<void> _trim(String seriesId) async {
    final keep = _ref.read(settingsProvider).following.keepEpisodes;
    for (final old in _past(seriesId, keep)) {
      if (!_eligible(seriesId)) return;
      _log.info('Keeping $keep episodes of $seriesId: removing ${old.item}');
      await _ref.read(libraryProvider.notifier).remove(old.id);
    }
  }

  /// How many downloads keeping [keep] episodes of each series would delete.
  int deletedBy(int keep) => _ref
      .read(trackedSeriesProvider)
      .where(enabledFor)
      .fold(0, (sum, s) => sum + _past(s.id, keep).length);

  List<LibraryEntry> _past(String seriesId, int keep) {
    if (keep == 0) return const [];
    final series = _ref
        .read(trackedSeriesProvider)
        .where((s) => s.id == seriesId)
        .firstOrNull;
    if (series == null) return const [];
    final entries = [
      for (final e in _ref.read(libraryProvider))
        if (e.origin == LibraryOrigin.series && e.item.series?.id == seriesId)
          e,
    ];
    final watched = [
      for (final e in entries)
        if (series.watchedItem(e.item)) e,
    ]..sort((a, b) => compareEpisodes(_number(a), _number(b)));
    final excess = entries.length - keep;
    return excess <= 0 ? const [] : watched.take(excess).toList();
  }

  static EpisodeNumber _number(LibraryEntry e) =>
      (season: e.item.season ?? 0, episode: e.item.episode ?? 0);

  Future<void> _ready(DownloadItem download) async {
    final entry = _ref
        .read(libraryProvider)
        .where((e) => e.downloadId == download.id)
        .firstOrNull;
    final series = entry?.item.series;
    if (entry == null || entry.origin != LibraryOrigin.series) return;
    if (series == null) return;
    // Taken off the lists while it was downloading; the file still stays.
    if (_ref.read(removedListTitlesProvider).contains(series.id)) {
      _log.info('Not announcing ${entry.item}: its series was removed');
      return;
    }
    if (!_ref.read(settingsProvider).notifications.notifyDownloadsReady) return;
    final item = entry.item;
    await _ref
        .read(notificationServiceProvider)
        .showNewEpisode(
          target: SeriesTarget(
            series.id,
            title: series.title,
            season: item.season,
            episodeId: item.id,
          ),
          title: '${series.title}: ready to watch',
          body: 'S${item.season} E${item.episode} · ${item.name} downloaded',
        );
  }

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  void dispose() {
    _retries.dispose();
    _watch?.close();
    _hold?.close();
    _settings?.close();
  }
}
