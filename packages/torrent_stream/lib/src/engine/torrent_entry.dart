import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:libtorrent_dart/libtorrent_dart.dart';

import '../engine_models.dart';
import '../models.dart';
import 'cancellation.dart';
import 'file_ranges.dart';
import 'piece_scheduler.dart';
import 'readable_bytes.dart';
import 'stream_host.dart';
import 'stream_files.dart';
import 'swarm_revival.dart';

/// Normal libtorrent priority for files downloaded in full.
const wantedPriority = 4;

class TorrentOwner {
  /// Files claimed in full, e.g. by a download.
  final wanted = <int>{};

  /// Files fetched in full for a stream, e.g. its subtitles; not claimed.
  final sidecars = <int>{};
  bool paused = false;
}

/// One torrent in the shared session and everyone holding it. Native calls
/// stay in the engine isolate.
class TorrentEntry {
  TorrentEntry({
    required this.infoHash,
    required this.handle,
    required this.savePath,
    required this.storage,
    this.private = false,
  });
  final String infoHash;
  final TorrentHandle handle;
  final bool private;
  String savePath;
  TorrentStorage storage;
  late final disk = FileRanges(() => savePath);

  // Materialize streamed files instead of storing their bytes in .parts.
  // Keep this choice for the entry lifetime, independently of download demand.
  final materialized = <int>{};
  late final streamFiles = StreamFiles(() => savePath, infoHash);
  Set<int>? _appliedMaterialized;

  /// Engine-created folders to delete when the torrent leaves.
  final temporary = <Directory>[];
  final owners = <String, TorrentOwner>{};
  final streams = <int, StreamHost>{};
  final lifetime = Cancellation();
  final ready = Completer<void>();
  List<TorrentFileEntry> files = const [];
  List<TorrentStreamFile> _snapshotFiles = const [];
  PieceScheduler? scheduler;
  Uint8List _base = Uint8List(0);
  bool? _appliedPause;
  Future<void>? _priorities;
  Set<int>? _appliedWanted;
  TorrentStatus? _status;
  List<int> _fileBytes = const [];
  bool _bulkAvailable = true;

  Set<int> get wanted => {
    for (final o in owners.values)
      if (!o.paused) ...{...o.wanted, ...o.sidecars},
  };

  /// Paused only when every owner paused it, so a stream always runs.
  bool get paused => owners.values.every((o) => o.paused);

  /// Waits for metadata, then downloads nothing until an owner wants it.
  Future<void> prepare(
    Future<void> Function(bool Function()) until, {
    Future<void> Function()? restore,
  }) async {
    await until(() {
      try {
        files = handle.getFiles();
        return files.isNotEmpty;
      } catch (_) {
        return false;
      }
    });
    _snapshotFiles = List.unmodifiable(files.map(fileOf));
    scheduler = PieceScheduler(handle, base: (p) => _base[p]);
    await applyWanted(until);
    applyPause();
    await restore?.call();
    if (!ready.isCompleted) ready.complete();
  }

  /// Downloads the files owners want, keeping stream windows in place.
  Future<void> applyWanted(Future<void> Function(bool Function()) until) {
    if (files.isEmpty) return Future.value();
    if (_priorities case final pending?) return pending;
    return _priorities = Future<void>(() async {
      do {
        await _setFiles(until);
      } while (!_wantedApplied());
    }).whenComplete(() => _priorities = null);
  }

  bool _wantedApplied() {
    final applied = _appliedWanted;
    final next = wanted;
    return _appliedMaterialized != null &&
        _appliedMaterialized!.length == materialized.length &&
        _appliedMaterialized!.containsAll(materialized) &&
        applied != null &&
        applied.length == next.length &&
        applied.containsAll(next);
  }

  Future<void> _setFiles(Future<void> Function(bool Function()) until) async {
    if (_wantedApplied()) return;
    final wanted = this.wanted;
    final materialized = {...this.materialized};
    final priorities = [
      for (final f in files)
        (wanted.contains(f.index) || materialized.contains(f.index)) &&
                (f.flags & 1) == 0
            ? wantedPriority
            : 0,
    ];
    final base = Uint8List(handle.numPieces);
    final length = handle.pieceLength;
    for (final f in files) {
      if (!wanted.contains(f.index) || f.size == 0 || (f.flags & 1) != 0) {
        continue;
      }
      final last = (f.offset + f.size - 1) ~/ length;
      for (var p = f.offset ~/ length; p <= last; p++) {
        base[p] = wantedPriority;
      }
    }
    handle.prioritizeFiles(priorities);
    // Materialization must not request the whole file while disk export runs.
    if (materialized.isNotEmpty) {
      _base = base;
      handle.prioritizePieces(base.toList());
      scheduler?.reapply();
    }
    // Priorities apply on libtorrent's thread; windows set before then
    // would be overwritten.
    await until(() {
      final applied = handle.getFilePriorities();
      for (var n = 0; n < priorities.length; n++) {
        if (applied[n] != priorities[n]) return false;
      }
      return true;
    });
    _base = base;
    // File priorities select physical storage, not the streaming demand.
    // Reset all piece priorities before restoring the scheduler's windows.
    if (materialized.isNotEmpty) handle.prioritizePieces(base.toList());
    scheduler?.reapply();
    _appliedWanted = wanted;
    _appliedMaterialized = materialized;
  }

  void applyPause() {
    final paused = this.paused;
    if (_appliedPause == paused) return;
    if (paused) {
      handle.pause();
      _appliedPause = true;
      return;
    }
    handle.resume();
    _appliedPause = false;
    try {
      handle.forceReannounce();
      handle.forceDhtAnnounce();
    } catch (_) {}
  }

  final _revival = SwarmRevival();

  /// Peers handed over by the app, which no tracker would name again.
  final _given = <(String, int)>{};

  void _reviveSwarm(TorrentStatus status) {
    if (paused || !_revival.due(status)) return;
    try {
      _revival.revive(handle);
      connect([
        for (final (address, port) in _given.toList())
          {'address': address, 'port': port},
      ]);
    } catch (_) {
      // The torrent may be leaving; the next check tries again.
    }
  }

  void connect(List peers) {
    for (final peer in peers) {
      _given.add((peer['address'] as String, peer['port'] as int));
      handle.connectPeer(
        address: peer['address'] as String,
        port: peer['port'] as int,
      );
    }
  }

  void refreshFiles() {
    files = handle.getFiles();
    _snapshotFiles = List.unmodifiable(files.map(fileOf));
  }

  TorrentStreamFile fileOf(TorrentFileEntry f) => TorrentStreamFile(
    index: f.index,
    path: f.path,
    length: f.size,
    isPadFile: (f.flags & 1) != 0,
  );

  /// Reads native state; throws when the handle is unusable.
  TorrentSnapshot snapshot() {
    final status = _status = handle.getStatus();
    _reviveSwarm(status);
    // piece_granularity: count only hash-verified pieces, not partial blocks.
    final verified = files.isEmpty
        ? _fileBytes
        : handle.getFileProgress(flags: 1);
    // Published progress waits for disk writes, so a file reported complete,
    // e.g. a subtitle, reads whole; streams track verification themselves.
    if (files.isNotEmpty) {
      _fileBytes = readableFileBytes(handle, files, verified);
    }
    List<int>? pieces;
    if (streams.isNotEmpty && _bulkAvailable) {
      // Compatibility with the hosted 1.1.2 package until the bulk API ships.
      try {
        pieces = (handle as dynamic).getPieces() as List<int>;
      } on NoSuchMethodError {
        _bulkAvailable = false;
      } on ArgumentError catch (error) {
        // A local checkout can still carry a published binary on an ABI that
        // hasn't been rebuilt. Fall back only for this missing native symbol.
        if (!error.toString().contains('torrent_get_pieces')) rethrow;
        _bulkAvailable = false;
      }
    }
    for (final stream in streams.values) {
      if (stream.indexMedia) {
        stream.indexing.refresh(verified[stream.file.index]);
      }
      stream.availability.update(
        offset: stream.file.offset,
        length: stream.file.size,
        pieceLength: handle.pieceLength,
        verifiedBytes: verified[stream.file.index],
        checking: status.state == 1 || status.state == 7,
        havePiece: handle.havePiece,
        pieces: pieces,
      );
    }
    return describe(status);
  }

  /// The last state read, e.g. as the torrent leaves.
  TorrentSnapshot describe([TorrentStatus? status]) {
    final s = status ?? _status;
    final live = status != null;
    return TorrentSnapshot(
      infoHash: infoHash,
      savePath: savePath,
      storage: storage,
      owners: Set.unmodifiable(owners.keys),
      pausedOwners: Set.unmodifiable({
        for (final e in owners.entries)
          if (e.value.paused) e.key,
      }),
      files: _snapshotFiles,
      wanted: Set.unmodifiable(wanted),
      fileBytes: List.unmodifiable([
        for (final f in files)
          f.index < _fileBytes.length
              ? _fileBytes[f.index].clamp(0, f.size)
              : 0,
      ]),
      paused: paused,
      transferState: live
          ? transferState(s!.state)
          : TorrentTransferState.unknown,
      checkingProgress: live && s!.state == 1 ? s.progress : 0,
      downloadBytesPerSecond: live ? s!.downloadPayloadRate.round() : 0,
      uploadBytesPerSecond: live ? s!.uploadPayloadRate.round() : 0,
      receivedBytes: s?.allTimeDownload ?? 0,
      uploadedBytes: s?.allTimeUpload ?? 0,
      verifiedBytes: s?.totalDone ?? 0,
      peers: live ? s!.numPeers : 0,
      seeds: live ? s!.numSeeds : 0,
      knownPeers: s?.listPeers ?? 0,
      connections: live ? s!.numConnections : 0,
      connectionCandidates: live ? s!.connectCandidates : 0,
      streams: List.unmodifiable([
        for (final stream in streams.values)
          StreamSnapshot(
            id: stream.id,
            owner: stream.owner,
            file: fileOf(stream.file),
            downloadedRanges: stream.availability.ranges,
            downloadedTimes: stream.downloadedTimes,
            indexStatus: stream.indexing.status,
            startupStatus: stream.bytes.startup.status,
            mediaDuration: stream.mediaIndex?.duration ?? 0,
            cachedBytes: stream.bytes.cachedBytes,
            servedBytes: stream.server?.servedBytes ?? 0,
            requests: stream.server?.requestCount ?? 0,
          ),
      ]),
      error: s == null || s.error.isEmpty ? null : s.error,
    );
  }
}

TorrentTransferState transferState(int? native) => switch (native) {
  1 => TorrentTransferState.checkingFiles,
  2 => TorrentTransferState.downloadingMetadata,
  3 => TorrentTransferState.downloading,
  4 => TorrentTransferState.finished,
  5 => TorrentTransferState.seeding,
  7 => TorrentTransferState.checkingResumeData,
  _ => TorrentTransferState.unknown,
};
