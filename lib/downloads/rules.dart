/// Pure download rules the queue applies: which files, how far along,
/// when sharing is done.
library;

import 'package:torrent_stream/torrent_stream.dart';

import 'models.dart';

/// [job]'s files by index: its selection, or every non-padding file.
/// Throws when the selection or renames name files the torrent lacks, or a
/// rename names a file outside the selection: renames apply to the whole
/// shared torrent, so they may only move this job's own files.
Map<int, TorrentStreamFile> chooseFiles(
  TorrentDownloadJob job,
  List<TorrentStreamFile> files,
) {
  final byIndex = {for (final f in files) f.index: f};
  final indices = job.selectedFileIndices.isEmpty
      ? [
          for (final f in files)
            if (!f.isPadFile) f.index,
        ]
      : job.selectedFileIndices;
  if (indices.isEmpty ||
      indices.any((i) => byIndex[i] == null || byIndex[i]!.isPadFile) ||
      job.renamedFiles.keys.any(
        (i) => byIndex[i] == null || !indices.contains(i),
      )) {
    throw ArgumentError('Invalid torrent file selection');
  }
  return {for (final i in indices) i: byIndex[i]!};
}

/// Whether a finished download that began sharing at [started] is done
/// sharing under [settings].
bool seedingDone(
  DownloadItem item,
  DownloadSettings settings,
  DateTime started,
) => switch (settings.seedingMode) {
  SeedingMode.disabled => true,
  SeedingMode.indefinitely => false,
  SeedingMode.limited =>
    item.uploadedBytes >= item.totalBytes * settings.seedRatio &&
        DateTime.now().difference(started) >= settings.seedTime,
};

/// [item] with [torrent]'s progress; rates only while it transfers.
/// [uploadedBefore] is what earlier runs shared, since the engine counts
/// from each add.
DownloadItem progressOf(
  DownloadItem item,
  TorrentSnapshot torrent, {
  required int uploadedBefore,
}) {
  final moving =
      item.status == DownloadStatus.downloading ||
      item.status == DownloadStatus.seeding;
  return item.copyWith(
    files: [
      for (final f in item.files)
        DownloadFileProgress(
          f.index,
          f.path,
          f.totalBytes,
          item.seedingStartedAt != null
              ? f.totalBytes
              : torrent.bytesOf(f.index),
        ),
    ],
    downloadBytesPerSecond: moving
        ? torrent.downloadBytesPerSecond.toDouble()
        : 0,
    uploadBytesPerSecond: moving ? torrent.uploadBytesPerSecond.toDouble() : 0,
    uploadedBytes: uploadedBefore + torrent.uploadedBytes,
    peers: moving ? torrent.peers : 0,
    seeds: moving ? torrent.seeds : 0,
  );
}

/// Whether a finished download's torrent is fetching its files again after
/// checking found them missing or damaged, e.g. deleted while the app was
/// closed. Sharing reports those files as complete, so it must not go on.
bool refetchingShared(DownloadItem item, TorrentSnapshot torrent) =>
    item.seedingStartedAt != null &&
    torrent.hasMetadata &&
    torrent.transferState == TorrentTransferState.downloading &&
    torrent.receivedBytes > 0 &&
    item.files.any((f) => torrent.bytesOf(f.index) < f.totalBytes);

/// One of [items] for each torrent they come from, the busiest: rates and
/// peers belong to the torrent, so adding up a pack's episodes would count
/// them again.
Iterable<DownloadItem> perTorrent(Iterable<DownloadItem> items) {
  final busiest = <String, DownloadItem>{};
  for (final item in items) {
    final key = item.infoHash ?? item.id;
    final held = busiest[key];
    if (held == null ||
        item.downloadBytesPerSecond + item.uploadBytesPerSecond >
            held.downloadBytesPerSecond + held.uploadBytesPerSecond) {
      busiest[key] = item;
    }
  }
  return busiest.values;
}

/// The torrents more than one of [items] is fetching from now.
Set<String> sharedTorrents(Iterable<DownloadItem> items) {
  final seen = <String>{}, shared = <String>{};
  for (final item in items) {
    if (item.status != DownloadStatus.downloading) continue;
    if (item.infoHash case final hash? when !seen.add(hash)) shared.add(hash);
  }
  return shared;
}
