import 'dart:convert';
import 'dart:typed_data';

import 'package:torrent_stream/torrent_stream.dart';

import 'download_detail.dart';

export 'download_detail.dart';

enum DownloadStatus {
  /// Waiting for the torrent's metadata.
  preparing,
  queued,
  downloading,
  seeding,
  paused,
  completed,
  failed,
  cancelled,
}

extension DownloadStatusTerminal on DownloadStatus {
  bool get isTerminal =>
      this == DownloadStatus.completed ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.cancelled;
}

/// What to download: a magnet or torrent metadata, and which of its files.
/// File indices are in torrent order; an empty selection means all files.
/// Renames are relative to [destinationDirectory].
class TorrentDownloadJob {
  TorrentDownloadJob({
    required this.title,
    required this.destinationDirectory,
    this.batchId,
    this.magnet,
    Uint8List? torrentData,
    Iterable<Uri> trackers = const [],
    List<int> selectedFileIndices = const [],
    Map<int, String> renamedFiles = const {},
    this.background = false,
  }) : torrentData = torrentData == null
           ? null
           : Uint8List.fromList(torrentData),
       trackers = List.unmodifiable(trackers),
       selectedFileIndices = List.unmodifiable(selectedFileIndices),
       renamedFiles = Map.unmodifiable(renamedFiles) {
    if ((magnet == null) == (torrentData == null)) {
      throw ArgumentError('A download needs a magnet or torrent metadata');
    }
  }
  final String title;
  final String? batchId;
  final Uri? magnet;
  final Uint8List? torrentData;
  final List<Uri> trackers;
  final String destinationDirectory;
  final List<int> selectedFileIndices;
  final Map<int, String> renamedFiles;

  /// Started by the app rather than the viewer: it runs one at a time,
  /// after the viewer's own downloads, and waits while the queue is held.
  final bool background;

  /// This job with its [background] flag set to [value].
  TorrentDownloadJob inBackground(bool value) => TorrentDownloadJob(
    title: title,
    destinationDirectory: destinationDirectory,
    batchId: batchId,
    magnet: magnet,
    torrentData: torrentData,
    trackers: trackers,
    selectedFileIndices: selectedFileIndices,
    renamedFiles: renamedFiles,
    background: value,
  );

  TorrentSource get source => magnet != null
      ? TorrentSource.magnet(magnet!)
      : TorrentSource.metadata(torrentData!, trackers: trackers);

  Map<String, dynamic> toJson() => {
    'title': title,
    if (batchId != null) 'batch': batchId,
    if (magnet != null) 'magnet': magnet.toString(),
    if (torrentData != null) 'torrent': base64Encode(torrentData!),
    if (trackers.isNotEmpty)
      'trackers': trackers.map((uri) => uri.toString()).toList(),
    'directory': destinationDirectory,
    'selection': selectedFileIndices,
    'renames': {for (final e in renamedFiles.entries) '${e.key}': e.value},
    if (background) 'background': true,
  };
  factory TorrentDownloadJob.fromJson(Map<String, dynamic> json) =>
      TorrentDownloadJob(
        title: json['title'] as String,
        batchId: json['batch'] as String?,
        magnet: switch (json['magnet']) {
          final String m => Uri.parse(m),
          _ => null,
        },
        torrentData: switch (json['torrent']) {
          final String t => base64Decode(t),
          _ => null,
        },
        trackers: [
          for (final value in (json['trackers'] as List? ?? const []))
            if (value is String) ?Uri.tryParse(value),
        ],
        destinationDirectory: json['directory'] as String,
        selectedFileIndices: (json['selection'] as List).cast<int>(),
        renamedFiles: (json['renames'] as Map<String, dynamic>).map(
          (key, value) => MapEntry(int.parse(key), value as String),
        ),
        background: json['background'] == true,
      );
}

class DownloadFileProgress {
  const DownloadFileProgress(
    this.index,
    this.path,
    this.totalBytes,
    this.downloadedBytes,
  );
  final int index;
  final String path;
  final int totalBytes;
  final int downloadedBytes;
}

class DownloadItem {
  DownloadItem({
    required this.id,
    required this.job,
    this.status = DownloadStatus.preparing,
    this.infoHash,
    this.files = const [],
    this.downloadBytesPerSecond = 0,
    this.uploadBytesPerSecond = 0,
    this.uploadedBytes = 0,
    this.peers = 0,
    this.seeds = 0,
    this.error,
    this.seedingStartedAt,
    this.detail,
  });
  final String id;
  final TorrentDownloadJob job;
  final DownloadStatus status;

  /// Known once the torrent is in the engine.
  final String? infoHash;
  final List<DownloadFileProgress> files;
  final double downloadBytesPerSecond;
  final double uploadBytesPerSecond;
  final int uploadedBytes;
  final int peers;
  final int seeds;
  final String? error;
  final DateTime? seedingStartedAt;

  /// Why it waits, or what it does besides fetching; null when [status]
  /// says it all.
  final DownloadDetail? detail;

  /// Stable owner prefix; preparation appends its unique attempt number.
  String get owner => 'download:$id';
  int get totalBytes => files.fold(0, (sum, f) => sum + f.totalBytes);
  int get downloadedBytes => files.fold(0, (sum, f) => sum + f.downloadedBytes);
  double get progress =>
      totalBytes == 0 ? 0 : (downloadedBytes / totalBytes).clamp(0, 1);
  bool get isDone =>
      files.isNotEmpty && files.every((f) => f.downloadedBytes >= f.totalBytes);

  /// File completion is independent of whether sharing is running or waiting.
  bool get hasFinishedDownloading =>
      seedingStartedAt != null ||
      status == DownloadStatus.completed ||
      status == DownloadStatus.seeding;

  bool sameState(DownloadItem other) {
    if ((
              id,
              job,
              status,
              infoHash,
              downloadBytesPerSecond,
              uploadBytesPerSecond,
              uploadedBytes,
              peers,
              seeds,
              error,
              seedingStartedAt,
              detail,
            ) !=
            (
              other.id,
              other.job,
              other.status,
              other.infoHash,
              other.downloadBytesPerSecond,
              other.uploadBytesPerSecond,
              other.uploadedBytes,
              other.peers,
              other.seeds,
              other.error,
              other.seedingStartedAt,
              other.detail,
            ) ||
        files.length != other.files.length) {
      return false;
    }
    for (var i = 0; i < files.length; i++) {
      final a = files[i], b = other.files[i];
      if ((a.index, a.path, a.totalBytes, a.downloadedBytes) !=
          (b.index, b.path, b.totalBytes, b.downloadedBytes)) {
        return false;
      }
    }
    return true;
  }

  DownloadItem copyWith({
    TorrentDownloadJob? job,
    DownloadStatus? status,
    String? infoHash,
    List<DownloadFileProgress>? files,
    double? downloadBytesPerSecond,
    double? uploadBytesPerSecond,
    int? uploadedBytes,
    int? peers,
    int? seeds,
    DateTime? seedingStartedAt,
    DownloadDetail? detail,
    String? error,
    bool clearError = false,
  }) => DownloadItem(
    id: id,
    job: job ?? this.job,
    status: status ?? this.status,
    infoHash: infoHash ?? this.infoHash,
    files: files ?? this.files,
    downloadBytesPerSecond:
        downloadBytesPerSecond ?? this.downloadBytesPerSecond,
    uploadBytesPerSecond: uploadBytesPerSecond ?? this.uploadBytesPerSecond,
    uploadedBytes: uploadedBytes ?? this.uploadedBytes,
    peers: peers ?? this.peers,
    seeds: seeds ?? this.seeds,
    seedingStartedAt: seedingStartedAt ?? this.seedingStartedAt,
    detail: detail ?? this.detail,
    error: clearError ? null : error ?? this.error,
  );

  /// At [value], with [detail] cleared, and transfer rates too unless still
  /// transferring.
  DownloadItem withStatus(DownloadStatus value, {String? error}) {
    final moving =
        value == DownloadStatus.downloading || value == DownloadStatus.seeding;
    return DownloadItem(
      id: id,
      job: job,
      status: value,
      infoHash: infoHash,
      files: files,
      downloadBytesPerSecond: moving ? downloadBytesPerSecond : 0,
      uploadBytesPerSecond: moving ? uploadBytesPerSecond : 0,
      uploadedBytes: uploadedBytes,
      peers: moving ? peers : 0,
      seeds: moving ? seeds : 0,
      error: error,
      seedingStartedAt: seedingStartedAt,
    );
  }
}

enum SeedingMode { disabled, limited, indefinitely }

/// Queue policy. Bandwidth, connections and discovery belong to the torrent
/// engine, shared with streaming.
class DownloadSettings {
  const DownloadSettings({
    this.maxActiveDownloads = 2,
    this.maxActiveSeeds = 5,
    this.seedingMode = SeedingMode.limited,
    this.seedRatio = 2,
    this.seedTime = const Duration(hours: 24),
    this.pauseWhileStreaming = true,
  });
  final int maxActiveDownloads;
  final int maxActiveSeeds;
  final SeedingMode seedingMode;
  final double seedRatio;
  final Duration seedTime;

  /// Leave the bandwidth to playback: downloads other than the one being
  /// watched wait while anything streams.
  final bool pauseWhileStreaming;
  void validate() {
    if (maxActiveDownloads < 1 ||
        maxActiveSeeds < 1 ||
        !seedRatio.isFinite ||
        seedRatio < 0 ||
        seedTime.isNegative) {
      throw ArgumentError('Invalid download queue limits');
    }
  }
}
