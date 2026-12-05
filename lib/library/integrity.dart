import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:logging/logging.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../settings/notifier.dart';
import '../shared/net/online.dart';
import '../torrents/providers.dart';
import 'models.dart';
import 'file_damage.dart';
import 'integrity_result.dart';
export 'integrity_result.dart';
import 'local_metadata.dart';
import 'notifier.dart';
import 'verification_session.dart';

final _log = Logger('sentorr.library.integrity');

final libraryIntegrityProvider = Provider<LibraryIntegrity>(
  LibraryIntegrity.new,
);

class IncompleteMedia implements Exception {
  const IncompleteMedia();
  @override
  String toString() =>
      'This file is incomplete or damaged. Verify and recover '
      'it to download the missing pieces.';
}

/// Checks the receiving file against its original torrent, independently of
/// the source's completion claim. Metadata already on the device is used
/// first; otherwise it is fetched while online.
class LibraryIntegrity {
  LibraryIntegrity(this.ref);
  final Ref ref;

  /// Checks run one at a time: two native sessions must not hash or write
  /// the same torrent's files together.
  Future<void> _tail = Future.value();

  Future<Uint8List?> metadata(LibraryEntry entry) async {
    if (await localMetadata(ref, entry) case final local?) return local;
    if (!await ref.read(internetProbeProvider)()) {
      _log.info(
        'No torrent metadata for ${entry.id} (${entry.infoHash}) on this '
        'device and no connection to fetch it',
      );
      return null;
    }
    return ref
        .read(torrentMetadataProvider)
        .fetch(entry.release, CancelToken());
  }

  /// Checks all selected-file pieces, regardless of container or failure offset.
  Future<IntegrityResult> check(
    LibraryEntry entry, {
    OnIntegrityProgress? onProgress,
  }) async {
    var stage = 'fetching torrent metadata';
    try {
      onProgress?.call(const IntegrityProgress(IntegrityStage.details));
      if (_busy(entry) case final busy?) return busy;
      final data = await metadata(entry);
      // A download of the same torrent may have started meanwhile.
      if (_busy(entry) case final busy?) return busy;
      if (data == null) {
        return const IntegrityResult(
          IntegrityState.unavailable,
          'Verification needs this torrent\'s details, which are not on this '
          'device. Connect to the internet and retry verification.',
        );
      }
      stage = 'checking local torrent data';
      _log.info('Verifying ${entry.id} (${entry.infoHash})');
      await verify(entry, entry.path, data, onProgress: onProgress);
      _log.info('Verified ${entry.id}');
      await _markVerified(entry);
      return const IntegrityResult(
        IntegrityState.valid,
        'No missing or damaged pieces found. All torrent pieces for this '
        'file are valid.',
      );
    } on IncompleteMedia {
      _log.info('Verification found damage in ${entry.id} (${entry.infoHash})');
      return const IntegrityResult(
        IntegrityState.damaged,
        'This file has missing or damaged data. Recover it to download '
        'the missing pieces.',
      );
    } on UnverifiableMedia {
      _log.info(
        'Verification of ${entry.id} (${entry.infoHash}) was inconclusive: '
        'boundary pieces shared with neighbouring files did not check',
      );
      return const IntegrityResult(
        IntegrityState.inconclusive,
        'Some pieces this file shares with neighbouring torrent files could '
        'not be confirmed. Recovering keeps valid data and downloads any '
        'pieces that fail.',
      );
    } on Object catch (error, stack) {
      _log.warning(
        'Could not verify ${entry.id} (${entry.infoHash}) while $stage',
        error,
        stack,
      );
      return const IntegrityResult(
        IntegrityState.unavailable,
        'Verification could not finish. Retry verification. If it keeps '
        'failing, check the app logs for the verification error.',
      );
    }
  }

  /// Refuses to hash a torrent another session is still downloading: both
  /// would hash, write and save resume state for the same files.
  IntegrityResult? _busy(LibraryEntry entry) {
    final items = ref.read(downloadQueueProvider).items;
    if (!activeTorrentHashes(items).contains(entry.infoHash)) return null;
    _log.info(
      'Not verifying ${entry.id} (${entry.infoHash}): its torrent is still '
      'downloading',
    );
    return const IntegrityResult(
      IntegrityState.unavailable,
      'This torrent is still downloading. Retry verification once its '
      'download finishes or is paused.',
    );
  }

  /// Hashes [path], [entry]'s file or a copy of it on its way, against
  /// [data]. Throws [IncompleteMedia] or [UnverifiableMedia] when it fails.
  Future<void> verify(
    LibraryEntry entry,
    String path,
    Uint8List data, {
    OnIntegrityProgress? onProgress,
  }) {
    final run = _tail.then(
      (_) => _verify(entry, path, data, onProgress: onProgress),
    );
    _tail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _verify(
    LibraryEntry entry,
    String path,
    Uint8List data, {
    OnIntegrityProgress? onProgress,
  }) async {
    const owner = 'verification';
    StreamSubscription<List<TorrentSnapshot>>? checking;
    // The engine saves resume state when it closes. Only the library file's
    // belongs there; a copy's partial must not remap the torrent's file.
    // Read before the engine exists, so a failure here cannot leak it.
    final resume = resumeFileOf(entry);
    final kept = path == entry.path
        ? null
        : await resume.exists()
        ? await resume.readAsBytes()
        : Uint8List(0);
    final engine = TorrentEngine(
      settings: verificationSettingsOf(ref.read(settingsProvider).network),
    );
    try {
      onProgress?.call(const IntegrityProgress(IntegrityStage.file));
      final hash = await engine.add(
        TorrentSource.metadata(data, expectedInfoHash: entry.infoHash),
        owner: owner,
        directory: entry.saveDirectory,
        storage: TorrentStorage.kept,
      );
      final files = await engine.metadata(hash);
      final file = files.where((f) => f.index == entry.fileIndex).firstOrNull;
      if (file == null) throw const UnverifiableMedia();
      if (!await File(path).exists() ||
          await File(path).length() != file.length) {
        throw const IncompleteMedia();
      }
      await engine.rename(hash, {
        entry.fileIndex: p.relative(path, from: entry.saveDirectory),
      });
      onProgress?.call(const IntegrityProgress(IntegrityStage.pieces));
      if (onProgress != null) {
        // Monotonic: a check libtorrent began on add may yield to the recheck.
        var fraction = 0.0;
        checking = engine.states.listen((torrents) {
          final t = torrents.where((t) => t.infoHash == hash).firstOrNull;
          if (t?.transferState != TorrentTransferState.checkingFiles) return;
          fraction = max(fraction, t!.checkingProgress);
          onProgress(IntegrityProgress(IntegrityStage.pieces, fraction));
        }, onError: (Object _) {});
      }
      final bytes = await engine.verify(hash);
      await checking?.cancel();
      onProgress?.call(const IntegrityProgress(IntegrityStage.pieces, 1));
      if (entry.fileIndex >= bytes.length ||
          bytes[entry.fileIndex] != file.length) {
        // Boundary-piece ambiguity cannot explain an invalid header.
        // Keep full hashing for every format; this supplies extra evidence
        // when a multi-file torrent lacks neighbouring boundary bytes.
        if (hasMissingHeader(path, mediaName: entry.path) ||
            files.where((f) => !f.isPadFile && f.length > 0).length == 1) {
          throw const IncompleteMedia();
        }
        throw const UnverifiableMedia();
      }
    } finally {
      await checking?.cancel();
      await engine.close();
      if (kept != null) await _restore(resume, kept);
    }
  }

  Future<void> _restore(File resume, Uint8List kept) async {
    try {
      if (kept.isEmpty) {
        if (await resume.exists()) await resume.delete();
      } else {
        await resume.writeAsBytes(kept, flush: true);
      }
    } on FileSystemException catch (error) {
      _log.warning('Could not restore ${resume.path}', error);
    }
  }

  /// Records that [entry]'s file checked intact, unless it changed since.
  /// Failing to record it leaves the file for another check, not invalid.
  Future<void> _markVerified(LibraryEntry entry) async {
    try {
      final library = ref.read(libraryProvider.notifier);
      final current = library.entry(entry.id);
      if (current == null || !current.sameFile(entry)) return;
      await library.update(current.verified(DateTime.now()));
    } on Object catch (error, stack) {
      _log.warning('Could not record verifying ${entry.id}', error, stack);
    }
  }

  /// Reuses existing bytes; the torrent engine checks them and fetches missing
  /// pieces. The replacement queue record cannot inherit stale completion.
  Future<void> recover(LibraryEntry entry) async {
    try {
      await _recover(entry);
    } on Object catch (error, stack) {
      _log.warning(
        'Could not recover ${entry.id} (${entry.infoHash})',
        error,
        stack,
      );
      rethrow;
    }
  }

  Future<void> _recover(LibraryEntry entry) async {
    final data = await metadata(entry);
    if (data == null) {
      throw StateError('Connect to the internet to recover this file.');
    }
    // Replacing the download while a check hashes its files would race.
    await _tail;
    // Removed or replaced while waiting: recovering would bring it back.
    final library = ref.read(libraryProvider.notifier);
    if (!entry.sameFile(library.entry(entry.id))) {
      throw StateError('${entry.id} changed before its recovery started');
    }
    _log.info('Recovering ${entry.id} (${entry.infoHash})');
    final queue = ref.read(downloadQueueProvider);
    if (queue.items.any((d) => d.id == entry.downloadId)) {
      await queue.cancel(entry.downloadId);
    }
    final id = await queue.enqueue(
      TorrentDownloadJob(
        title: entry.item.label,
        torrentData: data,
        trackers: entry.release.trackers,
        destinationDirectory: entry.saveDirectory,
        selectedFileIndices: [entry.fileIndex],
        renamedFiles: {entry.fileIndex: entry.savedName},
      ),
    );
    await library.add(
      LibraryEntry(
        item: entry.item,
        downloadId: id,
        release: entry.release,
        fileIndex: entry.fileIndex,
        path: entry.path,
        addedAt: entry.addedAt,
        origin: entry.origin,
        reason: entry.reason,
        bytes: entry.bytes,
      ),
    );
  }
}
