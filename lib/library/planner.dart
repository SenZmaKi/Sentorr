import 'package:dio/dio.dart';

import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../downloads/queue.dart';
import '../downloads/torrents.dart';
import '../player/models.dart';
import '../player/stream/file_choice.dart';
import '../player/stream/session_config.dart';
import '../player/stream/reusable_torrent.dart';
import '../player/stream/torrent_playback.dart';
import '../player/torrent_search.dart';
import '../settings/notifier.dart';
import '../torrents/engine.dart';
import '../torrents/match.dart';
import '../torrents/models.dart';
import '../player/torrent_lookup.dart';
import '../torrents/resolution_models.dart';
import '../torrents/providers.dart';
import '../sync/served_files.dart';
import 'budget.dart';
import 'file_use.dart';
import 'layout.dart';
import 'models.dart';
import 'notifier.dart';
import 'planning_cancel.dart';

part 'planner_enqueue.dart';
part 'planner_retry.dart';
part 'planner_probe.dart';
part 'planner_replace.dart';

final _log = Logger('sentorr.library.planner');

/// Why an item could not be queued, in the viewer's terms.
class DownloadPlanException implements Exception {
  const DownloadPlanException(this.message);
  final String message;

  @override
  String toString() => message;
}

final downloadPlannerProvider = Provider<DownloadPlanner>(DownloadPlanner.new);

/// Starts copying an automatic download from a paired device that has it
/// instead of downloading it, owned by `origin` and picked for `reason`;
/// false when none does. The app provides it.
typedef PeerCopy = bool Function(
  PlaybackItem item,
  LibraryOrigin origin,
  String? reason,
);

final peerCopyProvider = Provider<PeerCopy>(
  (ref) =>
      (_, _, _) => false,
);

/// Turns "download this" into a queued download: finds a torrent, picks
/// the item's file from its metadata and names it in the library layout.
class DownloadPlanner {
  DownloadPlanner(this._ref);
  final Ref _ref;

  /// Automatic fallbacks after a torrent fails to queue, as many as
  /// streaming switches to on its own.
  static const maxFallbacks = TorrentPlayback.maxAutoSwitches;

  /// Queues [item] from [torrent], or the best torrent found; downloads
  /// from any [origin] but the viewer take only exact matches. [reason]
  /// says why smart downloads picked it. When a torrent can't be queued the
  /// next untried one is, as in streaming. Returns the torrent queued from;
  /// does nothing when [item] is already downloaded or being prepared, and
  /// copies an automatic one a paired device has.
  Future<TorrentCandidate?> download(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    LibraryOrigin origin = LibraryOrigin.manual,
    String? reason,
    CancelToken? cancel,
  }) => _downloadItem(
    item,
    torrent: torrent,
    origin: origin,
    reason: reason,
    cancel: cancel,
  );

  Future<void> downloadStream(
    PlaybackItem item,
    ReusableTorrent torrent, {
    Uint8List? metadata,
    required String directory,
    required TorrentStorage storage,
  }) async {
    await _downloadItem(
      item,
      reuse: (
        torrent: torrent,
        metadata: metadata,
        directory: directory,
        storage: storage,
      ),
    );
  }

  Future<TorrentCandidate?> _downloadItem(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    LibraryOrigin origin = LibraryOrigin.manual,
    String? reason,
    ({
      ReusableTorrent torrent,
      Uint8List? metadata,
      String directory,
      TorrentStorage storage,
    })?
    reuse,
    CancelToken? cancel,
  }) async {
    final library = _ref.read(libraryProvider.notifier);
    final planning = _ref.read(planningProvider.notifier);
    // On its way from a paired device, or being prepared already.
    if (_ref.read(copyingProvider).containsKey(item.id) ||
        _ref.read(planningProvider).contains(item.id)) {
      return null;
    }
    final known = library.entry(item.id);
    if (known != null &&
        offlineStateOf(known, _download(known.downloadId)) is! DownloadFailed) {
      return null;
    }
    // Reserved before the first await, so a second retry backs off.
    planning.start(item.id);
    try {
      // A failed download's torrent is not the first choice of its retry.
      final avoid = {?known?.release.infoHash};
      // Nobody to ask: a copy over the network beats a torrent.
      if (origin != LibraryOrigin.manual) {
        // Copies are offered only for items not being prepared; nothing
        // awaits between, so the reservation holds.
        planning.end(item.id);
        final copied = _ref.read(peerCopyProvider)(item, origin, reason);
        planning.start(item.id);
        if (copied) return null;
      }
      if (reuse != null) {
        final source = reuse.torrent;
        final candidate = TorrentCandidate(
          release: source.release,
          score: 0,
          qualityScore: 0,
          availabilityScore: 0,
          sizeScore: 0,
          requiresFileSelection: source.release.isPack,
        );
        await _enqueue(
          item,
          candidate,
          origin: origin,
          reason: reason,
          cancel: cancel,
          existingMetadata: reuse.metadata,
          directory: reuse.directory,
          storage: reuse.storage,
          fileIndex: source.fileIndex,
          reuse: true,
        );
        return candidate;
      }
      return await _queueFirstWorking(
        item,
        torrent: torrent,
        origin: origin,
        reason: reason,
        cancel: cancel,
        avoid: avoid,
      );
    } finally {
      planning.end(item.id);
    }
  }

  DownloadItem? _download(String id) =>
      _ref.read(downloadsProvider).value?.where((d) => d.id == id).firstOrNull;

  /// Queues [torrent] or the best found; each torrent that fails is
  /// skipped for the next untried one, up to [maxFallbacks] times. The
  /// search runs once, and only when no torrent was given or all given
  /// ones failed. Rethrows the last failure when nothing else is left.
  Future<TorrentCandidate> _queueFirstWorking(
    PlaybackItem item, {
    required LibraryOrigin origin,
    String? reason,
    required Set<String> avoid,
    TorrentCandidate? torrent,
    CancelToken? cancel,
  }) async {
    final automatic = origin != LibraryOrigin.manual;
    final failed = {...avoid};
    TorrentResolution? options;
    Object? lastError;
    StackTrace? lastStack;
    var candidate = torrent;
    for (var fallbacks = 0; ; fallbacks++) {
      if (candidate == null) {
        try {
          options ??= await whilePlanning(
            _ref.read(torrentSearchProvider)(item, cancel: cancel),
            cancel,
          );
        } catch (error) {
          if (lastError == null || _cancelled(error)) rethrow;
          Error.throwWithStackTrace(lastError, lastStack!);
        }
        // A pick the viewer agreed to is only replaced by one like it.
        final like = automatic ? null : torrent;
        // A first pick with every torrent avoided retries the best anyway.
        candidate =
            _untried(options!, failed, automatic, like: like) ??
            (fallbacks == 0 ? _untried(options, const {}, automatic) : null);
        if (candidate == null) {
          if (lastError != null) {
            Error.throwWithStackTrace(lastError, lastStack!);
          }
          throw DownloadPlanException(
            automatic
                ? 'No exact torrent match to download.'
                : "Couldn't find a torrent for this.",
          );
        }
      }
      cancel?.throwIfCancellationRequested();
      if (await _resumeFailed(item, candidate, origin)) return candidate;
      try {
        await _enqueue(
          item,
          candidate,
          origin: origin,
          reason: reason,
          cancel: cancel,
        );
        return candidate;
      } catch (error, stack) {
        // Once queued, another torrent would download it twice; a
        // cancelled season refuses every torrent alike.
        if (_cancelled(error) ||
            error is DownloadBudgetFull ||
            fallbacks >= maxFallbacks ||
            error is _FailedKept ||
            error is TorrentReleaseFailed ||
            error is FileSystemException ||
            _queued(item) ||
            _batchCancelled(item)) {
          rethrow;
        }
        _log.warning(
          'Could not queue $item from ${candidate.release.name}',
          error,
        );
        failed.add(candidate.release.infoHash);
        lastError = error;
        lastStack = stack;
        candidate = null;
      }
    }
  }

  /// The best of [options] not in [failed]; automatic downloads take only
  /// exact matches, and one standing in for [like] is exact or of the same
  /// quality.
  TorrentCandidate? _untried(
    TorrentResolution options,
    Set<String> failed,
    bool exactOnly, {
    TorrentCandidate? like,
  }) {
    final preferences = torrentPreferencesFor(
      _ref.read(settingsProvider).torrents,
    );
    return options.candidates
        .where(
          (c) =>
              !failed.contains(c.release.infoHash) &&
              ((!exactOnly && like == null) ||
                  (like != null &&
                      c.release.resolution == like.release.resolution) ||
                  TorrentMatch.forCandidate(c, preferences).exact),
        )
        .firstOrNull;
  }

  /// Whether [item] has a download that has not failed.
  bool _queued(PlaybackItem item) {
    final library = _ref.read(libraryProvider.notifier);
    final entry = library.entry(item.id);
    return entry != null && library.stateOf(entry) is! DownloadFailed;
  }

  bool _batchCancelled(PlaybackItem item) =>
      item.series != null &&
      item.season != null &&
      _ref
          .read(downloadQueueProvider)
          .batchCancelled('${item.series!.id}:season:${item.season}');

  bool _cancelled(Object error) =>
      (error is DioException && CancelToken.isCancel(error)) ||
      (error is TorrentStreamException &&
          error.code == TorrentStreamErrorCode.cancelled);
}
