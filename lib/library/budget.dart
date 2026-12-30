import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../following/notifier.dart';
import '../player/models.dart';
import '../player/session.dart';
import '../settings/notifier.dart';
import '../shared/disk_space.dart';
import '../smart_downloads/reserve.dart';
import '../watching/notifier.dart';
import 'budget_requests.dart';
import 'budget_usage.dart';
import 'file_use.dart';
import 'models.dart';
import 'notifier.dart';
import 'planning_cancel.dart';

export 'budget_requests.dart';
export 'budget_usage.dart';

part 'budget_disk.dart';

final _log = Logger('sentorr.library.budget');

/// A download or copy, or room held for one being queued, and its size.
typedef _Space = (LibraryEntry?, int);

final downloadBudgetProvider = Provider<DownloadBudget>((ref) {
  final budget = DownloadBudget(ref);
  ref.listen(settingsProvider.select((s) => s.downloads.budgetBytes), (
    before,
    now,
  ) {
    if (before != null && now < before) unawaited(budget.trim());
  });
  return budget;
});

/// The space the download budget allows and what fills it, for Settings.
final budgetUsageProvider = FutureProvider.autoDispose<BudgetUsage>((ref) {
  ref.watch(libraryProvider);
  // Which copies run, not how far along they are.
  ref.watch(copyingProvider.select((c) => c.keys.join(' ')));
  ref.watch(settingsProvider.select((s) => s.downloads.budgetBytes));
  // Sizes learned from metadata, for entries saved without one.
  ref.watch(
    downloadsProvider.select(
      (all) => all.value?.map((d) => '${d.id}:${d.totalBytes}').join(' '),
    ),
  );
  return ref.watch(downloadBudgetProvider).usage();
});

/// Keeps downloads and copies within the space the viewer gave them. Each
/// counts at its full size from when it is queued, so the budget holds
/// before it finishes. Room is made by deleting watched automatic
/// downloads, and for anything but a smart pick, unwatched smart picks too;
/// the viewer's own downloads are never deleted.
class DownloadBudget {
  DownloadBudget(this._ref);
  final Ref _ref;

  /// Room held for items being queued, until their library entry counts.
  final _held = <String, int>{};
  Future<void> _tail = Future.value(), _askTail = Future.value();

  /// Budgets suggested when raising one, rounded up to this.
  static const raiseStep = 5 * 1024 * 1024 * 1024;

  int get _budget => _ref.read(settingsProvider).downloads.budgetBytes;

  Future<BudgetUsage> usage() async {
    var yours = 0, automatic = 0;
    for (final (entry, bytes) in await _sizes()) {
      entry?.automatic ?? false ? automatic += bytes : yours += bytes;
    }
    return BudgetUsage(yours: yours, automatic: automatic, budget: _budget);
  }

  /// Holds room for [bytes] of [item] from [origin] until [release]. Makes
  /// it by deleting what may be deleted; when that is not enough asks the
  /// viewer to raise the budget for their own downloads, and throws
  /// [DownloadBudgetFull] when they don't or nobody asked for it. A
  /// [cancel] withdraws the question and throws its cancellation. Other
  /// downloads' checks go on while the viewer is asked; only the viewer's
  /// own wait, so they are asked one at a time.
  ///
  /// With the Downloads folder it goes to as [root], the drive must have
  /// room as well, for all of it but the bytes it already [has] there. That
  /// is no question for the viewer: throws [DownloadDiskFull].
  Future<void> hold(
    PlaybackItem item,
    int bytes,
    LibraryOrigin origin, {
    CancelToken? cancel,
    String? root,
    int has = 0,
  }) async {
    var asked = false;
    while (true) {
      final request = await _serial(() async {
        cancel?.throwIfCancellationRequested();
        final sizes = await _sizes(except: item.id);
        if (root != null) {
          await _fitDisk(item, bytes - has, origin, root, sizes, cancel);
        }
        final used = sizes.fold(0, (sum, s) => sum + s.$2);
        final short = used + bytes - _budget;
        if (short > 0) {
          final freed = _choose(sizes, short, origin: origin);
          if (freed != null) {
            // Nothing is deleted for a download that won't come.
            cancel?.throwIfCancellationRequested();
            await _delete(freed, 'make room for $item');
          } else if (origin != LibraryOrigin.manual || asked) {
            // Raised once already: someone else took the room meanwhile.
            _log.info('No room for $item in the download budget');
            throw const DownloadBudgetFull();
          } else {
            return _request(item, bytes, used);
          }
        }
        // Its planner already stopped waiting; held room would never return.
        cancel?.throwIfCancellationRequested();
        _held[item.id] = bytes;
        return null;
      });
      if (request == null) return;
      // Null when the budget changed while an earlier question was open:
      // this one may fit now, so it is checked again before asking.
      final raised = await _asking(
        () async =>
            _budget == request.budget ? await _raise(request, cancel) : null,
      );
      cancel?.throwIfCancellationRequested();
      if (raised == null) continue;
      asked = true;
      if (!raised) {
        _log.info('No room for $item in the download budget');
        throw const DownloadBudgetFull();
      }
    }
  }

  /// Makes room for [entry], already counted as it is on its way, e.g. a
  /// copy; throws as [hold] does.
  Future<void> fit(LibraryEntry entry, {CancelToken? cancel}) async {
    final partial = File('${entry.path}.part');
    await hold(
      entry.item,
      entry.bytes ?? 0,
      entry.origin,
      cancel: cancel,
      root: p.dirname(entry.saveDirectory),
      has: await partial.exists() ? await partial.length() : 0,
    );
    release(entry.id);
  }

  /// Stops holding room for [itemId]; its library entry counts instead.
  void release(String itemId) => _held.remove(itemId);

  /// Deletes what may be deleted until downloads fit the budget again,
  /// e.g. after it was lowered.
  Future<void> trim() => _serial(() async {
    await _delete(_excess(await _sizes(), _budget), 'fit a lowered budget');
  });

  /// The bytes lowering the budget to [budget] would delete.
  Future<int> freedBy(int budget) => _serial(() async {
    final sizes = await _sizes();
    final bytes = {for (final (e, b) in sizes) ?e?.id: b};
    return _excess(sizes, budget).fold<int>(0, (sum, e) => sum + bytes[e.id]!);
  });

  /// What goes for [sizes] to fit [budget], or come as close as it can.
  List<LibraryEntry> _excess(List<_Space> sizes, int budget) {
    final short = sizes.fold(0, (sum, s) => sum + s.$2) - budget;
    if (short <= 0) return const [];
    return _choose(sizes, short, origin: LibraryOrigin.manual) ??
        _deletable(sizes, LibraryOrigin.manual);
  }

  BudgetRequest _request(PlaybackItem item, int bytes, int used) {
    final needed = used + bytes;
    return BudgetRequest(
      item: item,
      bytes: bytes,
      used: used,
      budget: _budget,
      suggested: (needed + raiseStep - 1) ~/ raiseStep * raiseStep,
    );
  }

  Future<bool> _raise(BudgetRequest request, CancelToken? cancel) async {
    cancel?.throwIfCancellationRequested();
    final requests = _ref.read(budgetRequestsProvider.notifier);
    final item = request.item, suggested = request.suggested;
    final answer = requests.ask(request);
    // A cancelled download stops waiting on the viewer, and frees the
    // budget for everything queued behind it.
    unawaited(cancel?.whenCancel.then((_) => requests.withdraw(request)));
    final raise = await answer;
    if (!raise || (cancel?.isCancelled ?? false)) return false;
    _log.info('Raising the download budget to $suggested for $item');
    // The viewer may have raised it further while asked; never lower it.
    await _ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            downloads: s.downloads.copyWith(
              budgetBytes: max(s.downloads.budgetBytes, suggested),
            ),
          ),
        );
    return true;
  }

  /// The fewest deletable entries, oldest first, that free [short] bytes;
  /// null when all of them would not.
  List<LibraryEntry>? _choose(
    List<_Space> sizes,
    int short, {
    required LibraryOrigin origin,
  }) {
    final bytes = {for (final (e, b) in sizes) ?e?.id: b};
    final chosen = <LibraryEntry>[];
    var freed = 0;
    for (final entry in _deletable(sizes, origin)) {
      if (freed >= short) break;
      chosen.add(entry);
      freed += bytes[entry.id]!;
    }
    return freed >= short ? chosen : null;
  }

  /// What may go to make room for [origin], first to go first: watched
  /// automatic downloads, then unless it is a smart pick itself, unwatched
  /// smart picks. What is playing stays.
  List<LibraryEntry> _deletable(List<_Space> sizes, LibraryOrigin origin) {
    final history = {for (final e in _ref.read(watchHistoryProvider)) e.id: e};
    final followed = {
      for (final s in _ref.read(followedSeriesProvider)) s.id: s,
    };
    final playing = _ref.read(playerSessionProvider)?.current?.id;
    final copying = _ref.read(copyingProvider);
    final candidates = [
      for (final (e, _) in sizes)
        if (e != null &&
            e.automatic &&
            e.id != playing &&
            !copying.containsKey(e.id) &&
            fileInUse(_ref, e) == null)
          e,
    ]..sort((a, b) => a.addedAt.compareTo(b.addedAt));
    final watched = [
      for (final e in candidates)
        if (isWatched(e.item, history, followed)) e,
    ];
    return [
      ...watched,
      if (origin != LibraryOrigin.smart)
        for (final e in candidates)
          if (e.origin == LibraryOrigin.smart && !watched.contains(e)) e,
    ];
  }

  /// Deletes [entries] unless, by the time each goes, it was replaced,
  /// became the viewer's own or started playing or copying.
  Future<void> _delete(List<LibraryEntry> entries, String why) async {
    if (entries.isEmpty) return;
    _log.info('Deleting ${entries.length} automatic downloads to $why');
    final origins = {for (final e in entries) e.id: e.origin};
    await _ref
        .read(libraryProvider.notifier)
        .removeEntries(
          entries,
          still: (now) {
            final kept =
                !now.automatic ||
                now.origin != origins[now.id] ||
                _ref.read(playerSessionProvider)?.current?.id == now.id ||
                _ref.read(copyingProvider).containsKey(now.id);
            if (kept) _log.info('Keeping ${now.item}: it changed meanwhile');
            return !kept;
          },
        );
  }

  /// Every download and copy with the space it takes, and room held for
  /// items being queued, which has no entry yet.
  Future<List<_Space>> _sizes({String? except}) async {
    final downloads = {
      for (final d in _ref.read(downloadsProvider).value ?? const []) d.id: d,
    };
    final copying = _ref.read(copyingProvider);
    final entries = {
      for (final e in _ref.read(libraryProvider))
        if (!_gone(e, downloads[e.downloadId])) e.id: e,
      for (final c in copying.values) c.entry.id: c.entry,
    }..remove(except);
    return [
      for (final e in entries.values)
        (e, await entrySize(e, downloads[e.downloadId])),
      for (final MapEntry(key: id, value: bytes) in _held.entries)
        if (id != except && !entries.containsKey(id)) (null, bytes),
    ];
  }

  /// Whether [entry]'s file is gone, asking the queue too: a download just
  /// queued has no file yet, and may not have been published.
  bool _gone(LibraryEntry entry, DownloadItem? download) =>
      fileGone(entry, download) &&
      _ref
          .read(downloadQueueProvider)
          .items
          .where((d) => d.id == entry.downloadId)
          .every((d) => d.hasFinishedDownloading);

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  /// Questions to the viewer, one at a time, apart from [_serial].
  Future<T> _asking<T>(Future<T> Function() task) {
    final result = _askTail.then((_) => task());
    _askTail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}
