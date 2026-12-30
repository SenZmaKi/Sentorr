import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../collections/next.dart';
import '../downloads/background_hold.dart';
import '../downloads/manager.dart';
import '../following/notifier.dart';
import '../following/tracked.dart';
import '../library/budget.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../library/planner.dart';
import '../player/models.dart';
import '../settings/models.dart';
import '../settings/notifier.dart';
import '../sync/copies.dart';
import '../watching/notifier.dart';
import 'backoff.dart';
import 'candidates.dart';
import 'dismissals.dart';
import 'models.dart';
import 'providers.dart';
import 'reserve.dart';
import 'upkeep.dart';

export 'providers.dart';

final _log = Logger('sentorr.smart_downloads');

final smartDownloadsProvider = Provider<SmartDownloads>((ref) {
  final smart = SmartDownloads(ref);
  ref.onDispose(smart.dispose);
  return smart;
});

/// Keeps the reserve of unwatched content at its target: deletes smart
/// downloads once watched and picks more while automatic downloads may
/// run and the viewer's own downloads are done.
class SmartDownloads {
  SmartDownloads(this._ref);
  final Ref _ref;

  static const startupDelay = Duration(minutes: 1);
  static const interval = Duration(minutes: 30);

  /// Waits for changes to settle, e.g. a run of watch progress.
  static const settle = Duration(seconds: 15);

  /// Torrent searches one run may make.
  static const maxAttempts = 6;

  final _subscriptions = <ProviderSubscription<Object?>>[];
  final _timers = <Timer>[];
  Timer? _debounce;
  CancelToken? _cancel;
  Future<void>? _running;
  bool _again = false, _paused = false;

  /// The clock failed picks wait by.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  /// Items whose download failed lately, tried again after a wait.
  late final _failed = PickBackoff(now: () => now());

  void start() {
    if (_timers.isNotEmpty) return;
    // Loaded now, so paired devices and backups get them before any run;
    // a failure is tried again, and logged, by the first run.
    _ref.read(smartDismissalsProvider).load().ignore();
    _subscriptions
      ..add(
        _ref.listen<SmartDownloadSettings>(
          settingsProvider.select((s) => s.smart),
          (before, now) {
            if (before?.enabled == true && !now.enabled) _cancel?.cancel();
            _soon(Duration.zero);
          },
        ),
      )
      ..add(
        _ref.listen<int>(
          settingsProvider.select((s) => s.downloads.budgetBytes),
          (_, _) => _soon(settle),
        ),
      )
      ..add(
        _ref.listen<BackgroundHold?>(backgroundHoldProvider, (_, hold) {
          if (hold != null) _cancel?.cancel();
          _soon(hold == null ? settle : Duration.zero);
        }),
      )
      ..add(
        _ref.listen(
          smartReserveProvider.select(
            (r) => (r.planned, r.watched.length, r.failed.length),
          ),
          (_, _) => _soon(settle),
        ),
      );
    _timers
      ..add(Timer(startupDelay, refill))
      ..add(Timer.periodic(interval, (_) => refill()));
  }

  /// Evicts what was watched and tops the reserve up. One run at a time;
  /// asked during one, another follows it.
  Future<void> refill() {
    if (_paused) return Future.value();
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = () async {
      do {
        _again = false;
        try {
          await _run();
        } catch (error, stack) {
          _log.warning('Smart downloads run failed', error, stack);
        }
      } while (_again && _ref.mounted);
    }().whenComplete(() => _running = null);
  }

  /// Hands automatic download [id], a smart pick or a series' episode, to
  /// the viewer: it stays when watched, and one still on its way downloads
  /// or copies as theirs.
  Future<void> keep(String id) async {
    if (_ref.read(copyingProvider).containsKey(id)) {
      _ref.read(peerCopiesProvider).promote(id);
      return;
    }
    final library = _ref.read(libraryProvider.notifier);
    final entry = library.entry(id);
    if (entry == null || !entry.automatic) return;
    _log.info('Keeping ${entry.item}');
    // Watched already, it may be waiting to be deleted.
    library.keep(id);
    await library.update(entry.owned(LibraryOrigin.manual));
    final queue = _ref.read(downloadQueueProvider);
    if (queue.items.any((d) => d.id == entry.downloadId)) {
      await queue.promote(entry.downloadId);
    }
  }

  /// Runs [action] with no run going and none starting meanwhile, e.g.
  /// to hand every smart download to the viewer before turning them off.
  Future<T> paused<T>(Future<T> Function() action) async {
    _paused = true;
    _cancel?.cancel();
    try {
      // A pick being queued lands first, so [action] sees it.
      await _running;
      return await action();
    } finally {
      _paused = false;
      _soon(Duration.zero);
    }
  }

  /// Deletes [id] and picks something else instead.
  Future<void> remove(String id) async {
    await _ref.read(smartDismissalsProvider).add(id);
    if (_ref.read(copyingProvider)[id]?.entry.origin == LibraryOrigin.smart) {
      await _ref.read(peerCopiesProvider).cancel(id);
    }
    final library = _ref.read(libraryProvider.notifier);
    // Kept or downloaded by the viewer meanwhile: it is no longer a pick.
    if (library.entry(id)?.origin == LibraryOrigin.smart) {
      await library.remove(id);
    }
    _soon(Duration.zero);
  }

  /// Deletes every smart download.
  Future<void> clear() async {
    _cancel?.cancel();
    if (_copying) {
      await _ref.read(peerCopiesProvider).cancelAll(LibraryOrigin.smart);
    }
    await _ref.read(libraryProvider.notifier).removeAll({
      for (final e in _ref.read(libraryProvider))
        if (e.origin == LibraryOrigin.smart) e.id,
    });
  }

  /// Whether any pick is being copied from a paired device.
  bool get _copying => _ref
      .read(copyingProvider)
      .values
      .any((c) => c.entry.origin == LibraryOrigin.smart);

  void _soon(Duration delay) {
    _debounce?.cancel();
    _debounce = Timer(delay, refill);
  }

  void _status(SmartStatus status) {
    if (_ref.mounted) _ref.read(smartStatusProvider.notifier).set(status);
  }

  Future<void> _run() async {
    final settings = _ref.read(settingsProvider).smart;
    if (!settings.enabled) {
      _status(SmartStatus.off);
      if (_copying) {
        await _ref.read(peerCopiesProvider).cancelAll(LibraryOrigin.smart);
      }
      return dropUnfinishedSmartDownloads(_ref);
    }
    // Owned before the first await, so turning off mid-run cancels it.
    final cancel = _cancel = CancelToken();
    final hold = _ref.read(backgroundHoldProvider);
    if (hold == BackgroundHold.playback) {
      return _status(SmartStatus.waitingForPlayback);
    }
    await evictSmartDownloads(_ref, _failed);
    if (cancel.isCancelled) return;
    if (hold != null) {
      return _status(switch (hold) {
        BackgroundHold.offline => SmartStatus.offline,
        _ => SmartStatus.waitingForWifi,
      });
    }
    if (viewerDownloading(_ref)) {
      return _status(SmartStatus.waitingForDownloads);
    }
    if (_settled(_target)) return;
    final history = _ref.read(watchHistoryProvider);
    final series = _ref.read(trackedSeriesProvider);
    if (history.isEmpty && series.isEmpty) {
      return _status(SmartStatus.noHistory);
    }
    _status(SmartStatus.filling);
    final dismissed = await _ref.read(smartDismissalsProvider).load();
    final watched = {for (final e in history) e.id: e};
    final followed = {
      for (final s in _ref.read(followedSeriesProvider)) s.id: s,
    };
    bool skip(PlaybackItem item) =>
        dismissed.contains(item.id) ||
        _failed.waiting(item.id) ||
        !downloadable(_ref, item.id) ||
        _ref.read(libraryProvider.notifier).entry(item.id) != null ||
        isWatched(item, watched, followed);
    final films = await _ref.read(nextInCollectionsProvider.future);
    if (cancel.isCancelled || !_ref.mounted) return;
    var attempts = 0;
    await for (final pick in smartCandidates(
      imdb: _ref.read(imdbRepositoryProvider),
      history: history,
      series: series,
      films: films,
      skip: skip,
    )) {
      if (cancel.isCancelled || !_ref.mounted) return;
      if (_ref.read(backgroundHoldProvider) != null) return;
      if (!_ref.read(settingsProvider).smart.enabled) return;
      if (attempts++ >= maxAttempts) break;
      _log.info('Picking $pick');
      try {
        await _ref
            .read(downloadPlannerProvider)
            .download(
              pick.item,
              origin: LibraryOrigin.smart,
              reason: pick.reason,
              cancel: cancel,
            );
        _failed.succeeded(pick.item.id);
      } on DownloadBudgetFull {
        return _status(SmartStatus.overBudget);
      } catch (error) {
        if (cancel.isCancelled) return;
        final wait = _failed.failed(pick.item.id);
        _log.info(
          'Could not pick ${pick.item}: $error; '
          'trying it again in ${wait.inMinutes} minutes at the earliest',
        );
      }
      if (_settled(_target)) return;
    }
    if (!cancel.isCancelled && _ref.mounted) {
      final reserve = _ref.read(smartReserveProvider);
      _status(
        reserve.pending > Duration.zero
            ? SmartStatus.downloading
            : SmartStatus.nothingToPick,
      );
    }
  }

  /// The target now, as it may change during a run.
  Duration get _target => _ref.read(settingsProvider).smart.target;

  /// Sets the status and says true when the reserve needs nothing more.
  bool _settled(Duration target) {
    final reserve = _ref.read(smartReserveProvider);
    if (reserve.planned >= target) {
      _status(
        reserve.pending > Duration.zero
            ? SmartStatus.downloading
            : SmartStatus.full,
      );
      return true;
    }
    return false;
  }

  void dispose() {
    _cancel?.cancel();
    _debounce?.cancel();
    for (final t in _timers) {
      t.cancel();
    }
    for (final s in _subscriptions) {
      s.close();
    }
  }
}
