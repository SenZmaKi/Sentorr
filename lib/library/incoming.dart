import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/download_detail.dart';
import '../sync/device_kind.dart';
import 'models.dart';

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
  const CopyProgress(
    this.entry, {
    required this.from,
    this.fromKind,
    this.progress = 0,
    this.held,
  });
  final LibraryEntry entry;

  /// The device's name.
  final String from;
  final DeviceKind? fromKind;

  /// 0–1; 0 also while waiting for earlier copies.
  final double progress;

  /// Why an automatic copy waits; null while it may run.
  final DownloadDetail? held;

  OfflineState get state => Downloading(
    entry,
    progress: progress,
    status: OfflineProgress.copying,
    from: from,
    fromKind: fromKind,
    detail: held,
  );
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

/// A copy that stopped part-way. What arrived stays on disk, so trying
/// again goes on from it.
class FailedCopy {
  const FailedCopy(
    this.entry, {
    required this.from,
    required this.error,
    this.partialBytes = 0,
  });
  final LibraryEntry entry;

  /// The device's name.
  final String from;
  final String error;
  final int partialBytes;
}

/// The viewer's copies that failed since the app started, by item id.
final failedCopiesProvider =
    NotifierProvider<FailedCopies, Map<String, FailedCopy>>(FailedCopies.new);

class FailedCopies extends Notifier<Map<String, FailedCopy>> {
  @override
  Map<String, FailedCopy> build() => const {};

  void add(FailedCopy copy) => state = {...state, copy.entry.id: copy};
  void end(String id) {
    if (state.containsKey(id)) state = {...state}..remove(id);
  }
}
