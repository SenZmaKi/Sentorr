import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../downloads/background_hold.dart';
import '../downloads/download_detail.dart';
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

part 'copy_run.dart';

final _log = Logger('sentorr.sync.copies');

final peerCopiesProvider = Provider<PeerCopies>(PeerCopies.new);

/// One copy asked for: its source, and the entry it becomes.
class _CopyJob {
  _CopyJob(this.copy, this.entry);
  final PeerCopy copy;

  /// Replaced when the viewer takes over an automatic copy.
  LibraryEntry entry;

  /// The transfer in flight; each go at it has its own.
  PeerRequest request = PeerRequest();

  /// Withdraws its wait for download budget room when cancelled.
  final budget = CancelToken();

  /// Bytes are moving, so a hold must stop them.
  bool transferring = false;

  /// Waits for a hold to end, outside the queue.
  bool parked = false;
  double progress = 0;
}

/// Copies finished downloads from paired devices into this one's library,
/// one at a time, in the same layout as a download. An interrupted copy
/// resumes where its partial file ends. Automatic ones wait out playback
/// and mobile data, as automatic downloads do.
class PeerCopies {
  PeerCopies(this._ref);
  final Ref _ref;

  Future<void> _tail = Future.value();
  final _jobs = <String, _CopyJob>{};

  /// Where the viewer's failed copies came from, to try them again.
  final _failed = <String, PeerCopy>{};
  ProviderSubscription<BackgroundHold?>? _holds;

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
      if (_jobs.containsKey(media.id) || !downloadable(_ref, media.id)) {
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
      _forgetFailure(entry.id);
      final job = _jobs[entry.id] = _CopyJob(copy, entry);
      _show(job);
      _log.info('Copying ${media.item} from ${copy.deviceName}');
      if (entry.automatic) _watchHolds();
      _queue(job);
    }
  }

  /// Makes automatic copy [itemId] the viewer's own: it stays in the library
  /// as theirs, and no longer waits on holds. False when none runs.
  bool promote(String itemId) {
    final job = _jobs[itemId];
    if (job == null) return false;
    if (!job.entry.automatic) return true;
    _log.info('Keeping ${job.entry.item}, still copying');
    job.entry = job.entry.owned(LibraryOrigin.manual);
    _show(job);
    if (job.parked) _queue(job);
    return true;
  }

  /// Stops copying [itemId] and deletes what arrived of it.
  Future<void> cancel(String itemId) async {
    final copy = _ref.read(copyingProvider)[itemId];
    if (copy == null) return;
    _log.info('Cancelled copying ${copy.entry.item}');
    _ref.read(copyingProvider.notifier).end(itemId);
    if (_jobs.remove(itemId) case final job?) {
      job.request.cancel();
      job.budget.cancel();
    }
    _discard(copy.entry);
  }

  /// Cancels every copy smart downloads or a series asked for as [origin].
  Future<void> cancelAll(LibraryOrigin origin) async {
    for (final job in _jobs.values.toList()) {
      if (job.entry.origin == origin) await cancel(job.entry.id);
    }
  }

  /// Copies [itemId] again after it failed, going on from what arrived.
  void retry(String itemId) {
    if (_failed[itemId] case final copy?) start(CopyOffer([copy]));
  }

  /// Forgets failed copy [itemId] and deletes what arrived of it.
  void discardFailed(String itemId) {
    final failed = _ref.read(failedCopiesProvider)[itemId];
    if (failed == null) return;
    _log.info('Discarding what was copied of ${failed.entry.item}');
    _forgetFailure(itemId);
    _discard(failed.entry);
  }

  void _forgetFailure(String itemId) {
    _failed.remove(itemId);
    _ref.read(failedCopiesProvider.notifier).end(itemId);
  }

  /// Deletes [entry]'s partial file in the copy queue, so it cannot delete
  /// a replacement's.
  void _discard(LibraryEntry entry) {
    _tail = _tail
        .then((_) => _deletePartial(entry))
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

  void _queue(_CopyJob job) {
    job.parked = false;
    // A copy that fails unexpectedly must not stall the copies after it.
    _tail = _tail
        .then((_) => _copy(job))
        .catchError(
          (Object error, StackTrace stack) =>
              _log.warning('Copy queue failed', error, stack),
        );
  }

  /// Why [job] may not copy right now. Paired devices need no internet, so
  /// being offline holds nothing.
  DownloadDetail? _holdOn(_CopyJob job) {
    if (!job.entry.automatic) return null;
    return switch (_ref.read(backgroundHoldProvider)) {
      BackgroundHold.playback => DownloadDetail.waitsForPlayback,
      BackgroundHold.mobileData => DownloadDetail.waitsForWifi,
      BackgroundHold.offline || null => null,
    };
  }

  void _watchHolds() => _holds ??= _ref.listen(backgroundHoldProvider, (_, _) {
    for (final job in _jobs.values.toList()) {
      if (_holdOn(job) == null) {
        if (job.parked) _queue(job);
      } else if (job.transferring) {
        job.request.cancel();
      } else if (job.parked) {
        _show(job);
      }
    }
  });

  bool _wanted(_CopyJob job) =>
      _ref.mounted && identical(_jobs[job.entry.id], job);

  void _show(_CopyJob job) => _ref
      .read(copyingProvider.notifier)
      .set(
        CopyProgress(
          job.entry,
          from: job.copy.deviceName,
          fromKind: _ref.read(devicesProvider).byId(job.copy.deviceId)?.kind,
          progress: job.progress,
          held: job.parked ? _holdOn(job) : null,
        ),
      );

  static String _partial(LibraryEntry entry) => '${entry.path}.part';
}
