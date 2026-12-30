import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../settings/notifier.dart';
import 'deferred_removals.dart';
import 'file_use.dart';
import 'library_files.dart';
import 'models.dart';
import 'repository.dart';
import 'torrent_guard.dart';

final _log = Logger('sentorr.library');

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) =>
      throw StateError('Bootstrap must override libraryRepositoryProvider'),
);
final initialLibraryProvider = Provider<List<LibraryEntry>>(
  (ref) => throw StateError('Bootstrap must override initialLibraryProvider'),
);

/// The folder new downloads go to.
final downloadsDirectoryProvider = Provider<String>(
  (ref) =>
      ref.watch(settingsProvider.select((s) => s.downloads.directory)) ??
      ref.watch(appPathsProvider).defaultDownloadsDirectory.path,
);

/// Downloaded movies and episodes, newest first.
final libraryProvider = NotifierProvider<LibraryNotifier, List<LibraryEntry>>(
  LibraryNotifier.new,
);

class LibraryNotifier extends Notifier<List<LibraryEntry>> {
  late LibraryRepository _repository;
  late DeferredRemovals _deferred;

  @override
  List<LibraryEntry> build() {
    _repository = ref.watch(libraryRepositoryProvider);
    _deferred = DeferredRemovals(
      (entry, still) => removeEntries([entry], still: still),
      inUse: (entry) => fileInUse(ref, entry),
    );
    ref.onDispose(_deferred.dispose);
    return ref.watch(initialLibraryProvider);
  }

  LibraryEntry? entry(String id) => state.where((e) => e.id == id).firstOrNull;

  Future<void> add(LibraryEntry entry) {
    _log.info('Added ${entry.item} as download ${entry.downloadId}');
    return _commit([entry, ...state.where((e) => e.id != entry.id)]);
  }

  /// Replaces [entry]'s record where it stands, keeping the library's order.
  Future<void> update(LibraryEntry entry) {
    if (!state.any((e) => e.id == entry.id)) return Future.value();
    return _commit([for (final e in state) e.id == entry.id ? entry : e]);
  }

  /// Stops [id]'s download and deletes its file. Other episodes of the same
  /// torrent keep theirs, so files are removed here rather than by the
  /// torrent engine.
  Future<void> remove(String id) => removeAll({id});

  /// Stops downloads and deletes files once the engine releases each torrent.
  /// Forgets each entry only after cleanup succeeds, retaining failures to retry.
  Future<void> removeAll(Set<String> ids) => removeEntries([
    for (final e in state)
      if (ids.contains(e.id)) e,
  ]);

  /// [removeAll] for [entries] as they were: one replaced meanwhile, or no
  /// longer [still] wanted gone as it now is, stays. A file something
  /// still reads is deleted once it stops.
  Future<void> removeEntries(
    Iterable<LibraryEntry> entries, {
    bool Function(LibraryEntry current)? still,
  }) async {
    final queue = ref.read(downloadQueueProvider);
    final guard = ref.read(torrentGuardProvider);
    // One file that can't go, e.g. open elsewhere, doesn't keep the rest.
    (Object, StackTrace)? failure;
    bool current(LibraryEntry entry) {
      final now = this.entry(entry.id);
      return entry.sameFile(now) && (still?.call(now!) ?? true);
    }

    // Items can share resume state and folders; clean them up in order.
    for (final entry in entries.toList()) {
      // Replaced or kept while earlier ones were removed: it stays.
      if (!current(entry)) continue;
      if (fileInUse(ref, entry) case final reason?) {
        _deferred.defer(entry, reason, still: still);
        continue;
      }
      try {
        // Waits for an integrity check hashing these files, if one is.
        final removed = await guard.delete(entry.infoHash, () async {
          if (!current(entry)) return false;
          _log.info('Removing ${entry.item} and ${entry.path}');
          // Cleared from download history, the queue no longer knows it.
          // Throws when the engine may still hold the file.
          if (queue.items.any((d) => d.id == entry.downloadId)) {
            await queue.cancel(entry.downloadId);
          }
          await deleteLibraryFile(
            entry,
            others: state,
            root: ref.read(downloadsDirectoryProvider),
          );
          return true;
        });
        if (!removed) continue;
      } catch (error, stack) {
        _log.warning('Could not remove ${entry.item}; kept to retry', error);
        failure ??= (error, stack);
        continue;
      }
      await _commit([...state.where((e) => !e.sameFile(entry))]);
    }
    if (failure case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// Deletes files left for later that nothing reads any more; a timer
  /// does this while any wait.
  Future<void> removeDeferred() => _deferred.check();

  /// Queues [id]'s failed or paused download again.
  Future<void> retry(String id) async {
    final entry = this.entry(id);
    if (entry != null) {
      await ref.read(downloadQueueProvider).resume(entry.downloadId);
    }
  }

  Future<void> _commit(List<LibraryEntry> next) {
    state = List.unmodifiable(next);
    return _repository.save(state);
  }
}

/// Items being prepared for download: torrent found, file being chosen.
final planningProvider = NotifierProvider<PlanningNotifier, Set<String>>(
  PlanningNotifier.new,
);

/// Items whose download was just asked for, while cached and paired copies
/// are checked and offered. They show as [Planning], but apart from
/// [planningProvider], which reserves an item and would refuse the download
/// that follows.
final downloadLookupProvider = NotifierProvider<PlanningNotifier, Set<String>>(
  PlanningNotifier.new,
);

class PlanningNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void start(String id) => state = {...state, id};
  void end(String id) {
    if (ref.mounted) state = {...state}..remove(id);
  }
}

/// A file on its way from a paired device instead of a torrent. Its
/// [entry] joins the library once the file is complete.
class CopyProgress {
  const CopyProgress(this.entry, {required this.from, this.progress = 0});
  final LibraryEntry entry;

  /// The device's name.
  final String from;

  /// 0–1; 0 also while waiting for earlier copies.
  final double progress;
}

/// Items being copied from paired devices, by id.
final copyingProvider =
    NotifierProvider<CopyingNotifier, Map<String, CopyProgress>>(
      CopyingNotifier.new,
    );

class CopyingNotifier extends Notifier<Map<String, CopyProgress>> {
  @override
  Map<String, CopyProgress> build() => const {};

  void set(CopyProgress copy) => state = {...state, copy.entry.id: copy};
  void end(String id) => state = {...state}..remove(id);
}

/// Whether item [id] can be asked to download: not downloaded, on its
/// way, copying or in another review. A failed download can be again.
bool downloadable(Ref ref, String id) {
  if (ref.read(planningProvider).contains(id) ||
      ref.read(copyingProvider).containsKey(id)) {
    return false;
  }
  final entry = ref.read(libraryProvider.notifier).entry(id);
  if (entry == null) return true;
  final download = ref
      .read(downloadsProvider)
      .value
      ?.where((d) => d.id == entry.downloadId)
      .firstOrNull;
  return offlineStateOf(entry, download) is DownloadFailed;
}

/// Where item [id] stands offline.
final offlineStateProvider = Provider.family<OfflineState, String>((ref, id) {
  if (ref.watch(copyingProvider.select((all) => all[id])) case final copy?) {
    return copy.state;
  }
  if (ref.watch(planningProvider).contains(id) ||
      ref.watch(downloadLookupProvider).contains(id)) {
    return const Planning();
  }
  final entry = ref.watch(
    libraryProvider.select((all) => all.where((e) => e.id == id).firstOrNull),
  );
  if (entry == null) return const NotDownloaded();
  final download = ref.watch(
    downloadsProvider.select(
      (all) => all.value?.where((d) => d.id == entry.downloadId).firstOrNull,
    ),
  );
  return offlineStateOf(entry, download);
});

/// [entry]'s state given its download, or its file when the download was
/// cleared from history.
OfflineState offlineStateOf(LibraryEntry entry, DownloadItem? download) {
  if (download == null ||
      download.hasFinishedDownloading ||
      download.status == DownloadStatus.completed ||
      download.status == DownloadStatus.seeding) {
    return File(entry.path).existsSync()
        ? Downloaded(entry)
        : DownloadFailed(entry, 'The file is missing');
  }
  final progress = download.progress;
  return switch (download.status) {
    DownloadStatus.completed || DownloadStatus.seeding => Downloaded(entry),
    DownloadStatus.failed ||
    DownloadStatus.cancelled => DownloadFailed(entry, download.error),
    DownloadStatus.preparing => Downloading(
      entry,
      progress: progress,
      status: OfflineProgress.preparing,
    ),
    DownloadStatus.queued => Downloading(
      entry,
      progress: progress,
      status: OfflineProgress.queued,
    ),
    DownloadStatus.downloading => Downloading(
      entry,
      progress: progress,
      status: OfflineProgress.downloading,
    ),
    DownloadStatus.paused => Downloading(
      entry,
      progress: progress,
      status: OfflineProgress.paused,
    ),
  };
}

extension CopyState on CopyProgress {
  OfflineState get state => Downloading(
    entry,
    progress: progress,
    status: OfflineProgress.copying,
    from: from,
  );
}
