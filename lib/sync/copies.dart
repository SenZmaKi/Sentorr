import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../library/budget.dart';
import '../library/layout.dart';
import '../library/integrity.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../player/models.dart';
import '../shared/errors/error_reports.dart';
import 'client.dart';
import 'copy_files.dart';
import 'copy_offer.dart';
import 'copy_transfer.dart';
import 'devices.dart';
import 'peers.dart';
import 'service.dart';

final _log = Logger('sentorr.sync.copies');

final peerCopiesProvider = Provider<PeerCopies>(PeerCopies.new);

/// Copies finished downloads from paired devices into this one's library,
/// one at a time, in the same layout as a download. An interrupted copy
/// resumes where its partial file ends.
class PeerCopies {
  PeerCopies(this._ref);
  final Ref _ref;

  Future<void> _tail = Future.value();
  final _attempts = <String, PeerRequest>{};

  /// Withdraws an attempt's wait for download budget room when cancelled.
  final _budgetCancels = Expando<CancelToken>();

  /// How long the source may send nothing before the copy fails; its
  /// partial file stays, so trying again resumes it.
  @visibleForTesting
  Duration stallTimeout = const Duration(minutes: 2);

  /// What reachable devices hold of the items [asked] wants that this
  /// device has not got or is not getting.
  CopyOffer offer(bool Function(PlaybackItem item) asked) {
    final devices = _ref.read(devicesProvider);
    final peers = _ref.read(peersProvider);
    return CopyOffer.find([
      for (final d in devices.paired)
        if (peers[d.id] case final peer? when peer.online)
          (
            id: d.id,
            name: d.name,
            media: [
              ...peer.media,
              ...peer.streams.where((m) => m.version == m.bufferedVersion),
            ],
          ),
    ], (item) => asked(item) && downloadable(_ref, item.id));
  }

  /// Starts copying [item] from a device that has it; false when none
  /// does. For automatic downloads, which have no one to ask; [reason]
  /// says why smart downloads picked it.
  bool copyIfOffered(
    PlaybackItem item, {
    LibraryOrigin origin = LibraryOrigin.manual,
    String? reason,
  }) {
    final offer = this.offer((i) => i.id == item.id);
    if (offer.isEmpty) return false;
    start(offer, origin: origin, reason: reason);
    return true;
  }

  /// Queues [offer]'s copies; each shows as copying until it is in the
  /// library.
  void start(
    CopyOffer offer, {
    LibraryOrigin origin = LibraryOrigin.manual,
    String? reason,
  }) {
    final root = _ref.read(downloadsDirectoryProvider);
    for (final copy in offer.copies) {
      final media = copy.media;
      // The offer may have waited on a prompt while it started downloading.
      if (_attempts.containsKey(media.id) || !downloadable(_ref, media.id)) {
        _log.info('Not copying ${media.item}: already here or on its way');
        continue;
      }
      final layout = layoutFor(media.item, root, media.name);
      final entry = LibraryEntry(
        item: media.item,
        downloadId: 'copy:${copy.deviceId}:${media.id}',
        release: media.release,
        fileIndex: media.fileIndex,
        path: p.join(layout.directory, layout.name),
        addedAt: DateTime.now(),
        origin: origin,
        reason: reason,
        bytes: media.size,
      );
      _ref
          .read(copyingProvider.notifier)
          .set(CopyProgress(entry, from: copy.deviceName));
      _log.info('Copying ${media.item} from ${copy.deviceName}');
      final attempt = PeerRequest();
      _attempts[entry.id] = attempt;
      _budgetCancels[attempt] = CancelToken();
      // A copy that fails unexpectedly must not stall the copies after it.
      _tail = _tail
          .then((_) => _copy(copy, entry, attempt))
          .catchError(
            (Object error, StackTrace stack) =>
                _log.warning('Copy queue failed', error, stack),
          );
    }
  }

  /// Stops copying [itemId] and deletes what arrived of it.
  Future<void> cancel(String itemId) async {
    final copy = _ref.read(copyingProvider)[itemId];
    if (copy == null) return;
    _log.info('Cancelled copying ${copy.entry.item}');
    _ref.read(copyingProvider.notifier).end(itemId);
    if (_attempts.remove(itemId) case final attempt?) {
      attempt.cancel();
      _budgetCancels[attempt]?.cancel();
    }
    // Cleanup shares the copy queue so it cannot delete a replacement's files.
    _tail = _tail
        .then((_) => _deletePartial(copy.entry))
        .catchError(
          (Object error, StackTrace stack) =>
              _log.warning('Could not delete canceled copy', error, stack),
        );
  }

  Future<void> _deletePartial(LibraryEntry entry) async {
    final partial = File(_partial(entry));
    if (await partial.exists()) await partial.delete();
    final metadata = File('${partial.path}.json');
    if (await metadata.exists()) await metadata.delete();
  }

  bool _wanted(String id, PeerRequest attempt) =>
      _ref.mounted && identical(_attempts[id], attempt);

  Future<void> _copy(
    PeerCopy copy,
    LibraryEntry entry,
    PeerRequest attempt,
  ) async {
    final id = entry.id;
    if (!_wanted(id, attempt)) return;
    final partial = File(_partial(entry));
    final metadata = File('${partial.path}.json');
    var shown = DateTime.now();
    try {
      await _ref
          .read(downloadBudgetProvider)
          .fit(entry, cancel: _budgetCancels[attempt]);
      if (!_wanted(id, attempt)) return;
      final route = _ref.read(peersProvider.notifier).route(copy.deviceId);
      if (route == null) {
        throw PeerException("${copy.deviceName} can't be reached");
      }
      final transferred = await transferPeerCopy(
        _ref.read(syncServiceProvider).client,
        route,
        copy,
        partial,
        attempt: attempt,
        stall: stallTimeout,
        wanted: () => _wanted(id, attempt),
        paired: () =>
            _ref
                .read(peersProvider.notifier)
                .route(copy.deviceId)
                ?.fingerprint ==
            route.fingerprint,
        progress: (have) {
          if (DateTime.now().difference(shown) <= _tick) return;
          shown = DateTime.now();
          _progress(entry, copy, have / copy.media.size, attempt);
        },
      );
      if (!transferred) return;
      if (!_wanted(id, attempt)) return;
      // Without the torrent's details here or online, the copy joins
      // unchecked and the library audit checks it once they can be had.
      final integrity = _ref.read(libraryIntegrityProvider);
      final data = await integrity.metadata(entry);
      if (data != null) {
        await integrity.verify(entry, partial.path, data);
      }
      final verifiedAt = data == null ? null : DateTime.now();
      if (!_wanted(id, attempt)) return;
      final target = File(entry.path);
      await publishCopy(partial, entry.path);
      if (await metadata.exists()) await metadata.delete();
      if (!_wanted(id, attempt)) {
        if (await target.exists()) await target.delete();
        return;
      }
      await _ref
          .read(libraryProvider.notifier)
          .add(
            LibraryEntry(
              item: entry.item,
              downloadId: entry.downloadId,
              release: entry.release,
              fileIndex: entry.fileIndex,
              path: entry.path,
              addedAt: DateTime.now(),
              origin: entry.origin,
              reason: entry.reason,
              verifiedAt: verifiedAt,
              bytes: entry.bytes,
            ),
          );
      _log.info('Copied ${entry.item} from ${copy.deviceName}');
    } on DownloadBudgetFull {
      _log.info('No room to copy ${entry.item}');
    } catch (error, stack) {
      if (!_wanted(id, attempt)) return;
      // The partial file stays, so trying again resumes it.
      ErrorReports.report(
        "Couldn't copy ${entry.item.name} from ${copy.deviceName}",
        error,
        stack,
      );
    } finally {
      attempt.cancel();
      if (_wanted(id, attempt)) {
        _attempts.remove(id);
        _ref.read(copyingProvider.notifier).end(id);
      }
    }
  }

  static const _tick = Duration(milliseconds: 250);

  void _progress(
    LibraryEntry entry,
    PeerCopy copy,
    double progress,
    PeerRequest attempt,
  ) {
    if (!_wanted(entry.id, attempt)) return;
    _ref
        .read(copyingProvider.notifier)
        .set(
          CopyProgress(
            entry,
            from: copy.deviceName,
            progress: progress.clamp(0, 1),
          ),
        );
  }

  static String _partial(LibraryEntry entry) => '${entry.path}.part';
}
