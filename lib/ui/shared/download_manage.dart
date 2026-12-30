import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../downloads/manager.dart';
import '../../downloads/queue.dart';
import '../../library/download_review.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../library/pending_downloads.dart';
import '../../library/planner.dart';
import '../../library/season_download.dart';
import '../../library/torrent_changes.dart';
import '../../smart_downloads/controller.dart';
import '../../sync/copies.dart';
import '../../titles/episodes.dart';
import '../components/confirm_dialog.dart';
import '../pages/downloads/change_torrent_dialog.dart';
import 'download_actions.dart';
import 'download_removal.dart';
import 'title_format.dart';

/// Pausing, retrying, cancelling and deleting what was asked to download.
/// A row may be gone by the time a dialog is answered, so each works from
/// the app's container rather than the row, and looks again at what it is
/// about to delete.
extension DownloadManagement on WidgetRef {
  /// Pauses or resumes every episode of a season, including ones queued
  /// later.
  Future<void> pauseSeason(SeasonKey key, Set<String> ids, bool pause) async {
    final queue = read(downloadQueueProvider);
    final batch = '${key.$1}:season:${key.$2}';
    await reported(
      "Couldn't update season downloads",
      () => pause
          ? queue.pauseBatch(batch, itemIds: ids)
          : queue.resumeBatch(batch, itemIds: ids),
    );
  }

  /// Stops finding and queueing a season and cancels its downloads after
  /// asking; finished files stay.
  Future<void> cancelSeason(
    BuildContext context,
    SeasonKey key,
    Set<String> ids,
  ) async {
    final (seriesId, season) = key;
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await confirm(
      context,
      title: 'Cancel season $season?',
      message:
          'Stops its downloads and finding remaining episodes, and '
          'deletes partly downloaded files. Finished episodes are kept.',
      confirmLabel: 'Cancel season',
      cancelLabel: 'Keep downloading',
    )) {
      return;
    }
    await reported("Couldn't cancel season downloads", () async {
      container
          .read(downloadReviewsProvider.notifier)
          .cancelSeason(seriesId, season);
      container.read(seasonDownloadsProvider.notifier).cancel(seriesId, season);
      container
          .read(pendingDownloadsProvider.notifier)
          .cancelSeason(seriesId, season);
      await Future.wait([
        cancelGroup(container, (e) => _inSeason(e, key)),
        // Episodes still being queued are refused from here on.
        container
            .read(downloadQueueProvider)
            .cancelBatch('$seriesId:season:$season', itemIds: ids),
      ]);
    });
  }

  void pauseDownload(LibraryEntry entry) {
    final queue = read(downloadQueueProvider);
    unawaited(
      reported(
        "Couldn't pause ${itemLabel(entry.item)}",
        () => queue.pause(entry.downloadId),
      ),
    );
  }

  void resumeDownload(LibraryEntry entry) {
    final library = read(libraryProvider.notifier);
    unawaited(
      reported(
        "Couldn't resume ${itemLabel(entry.item)}",
        () => library.retry(entry.id),
      ),
    );
  }

  /// Runs failed [entry] again from what arrived, or finds a torrent anew
  /// when the queue no longer has it.
  Future<void> retryDownload(BuildContext context, LibraryEntry entry) async {
    final library = read(libraryProvider.notifier);
    var resumed = false;
    await reported("Couldn't try ${itemLabel(entry.item)} again", () async {
      resumed = await library.retry(entry.id);
      if (!resumed && context.mounted) await download(context, entry.item);
    });
  }

  /// Lets the viewer pick another torrent for unfinished or failed [entry].
  /// What arrived stays until the new one sends data; a file being streamed
  /// is left alone, and they are told so.
  Future<void> changeTorrent(BuildContext context, LibraryEntry entry) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await reported(
      "Couldn't change the torrent of ${itemLabel(entry.item)}",
      () async {
        if (container.read(changeRefusalProvider)(entry) case final reason?) {
          throw DownloadPlanException(reason);
        }
        final torrent = await askForTorrent(context, entry);
        if (torrent == null) return;
        await container
            .read(torrentChangesProvider.notifier)
            .change(entry, torrent);
      },
    );
  }

  /// Ends sharing [entry]'s finished download; its file stays.
  void stopSharing(LibraryEntry entry) {
    final queue = read(downloadQueueProvider);
    unawaited(
      reported(
        "Couldn't stop sharing ${itemLabel(entry.item)}",
        () => queue.stopSharing(entry.downloadId),
      ),
    );
  }

  /// Makes automatic download [entry] the viewer's own, so nothing deletes
  /// it but them.
  void keepDownload(LibraryEntry entry) {
    final smart = read(smartDownloadsProvider);
    unawaited(
      reported(
        "Couldn't keep ${itemLabel(entry.item)}",
        () => smart.keep(entry.id),
      ),
    );
  }

  /// Withdraws a deletion that waits for [entry]'s file to be let go.
  void undoDelete(LibraryEntry entry) =>
      read(libraryProvider.notifier).keep(entry.id);

  /// Stops [entry]'s unfinished download or copy and deletes its partial
  /// file, after asking. One that finishes while asking is asked about
  /// again, as the finished file it now is.
  Future<void> cancelDownload(BuildContext context, LibraryEntry entry) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final overlay = Navigator.of(context, rootNavigator: true).context;
    final label = itemLabel(entry.item);
    final copying = container.read(copyingProvider).containsKey(entry.id);
    final automatic = entry.origin == LibraryOrigin.series
        ? ' New episodes that download on their own skip it from now on.'
        : '';
    if (!await confirm(
      context,
      title: copying ? 'Cancel copy?' : 'Cancel download?',
      message: copying
          ? '$label stops copying and what arrived is deleted.$automatic'
          : '$label stops downloading and its partly downloaded file is '
                'deleted.$automatic',
      confirmLabel: copying ? 'Cancel copy' : 'Cancel download',
      cancelLabel: copying ? 'Keep copying' : 'Keep downloading',
    )) {
      return;
    }
    await reported("Couldn't cancel $label", () async {
      if (container.read(copyingProvider).containsKey(entry.id)) {
        await leaveOut(container, entry);
        return container.read(peerCopiesProvider).cancel(entry.id);
      }
      final library = container.read(libraryProvider.notifier);
      final now = library.entry(entry.id);
      // Gone, or replaced by a download this was not asked about. A copy
      // that finished took the path it was copying to.
      if (now == null ||
          (copying ? now.path != entry.path : !entry.sameFile(now))) {
        return;
      }
      if (library.stateOf(now) is Downloaded) {
        if (overlay.mounted) {
          await deleteFinished(container, overlay, now, meanwhile: true);
        }
        return;
      }
      await leaveOut(container, now);
      await library.removeEntries([now], unfinished: true);
    });
  }

  /// Deletes [entry] after asking: its finished file, or what a failed
  /// download left. A failed one with nothing on disk just goes.
  Future<void> deleteDownload(BuildContext context, LibraryEntry entry) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final overlay = Navigator.of(context, rootNavigator: true).context;
    final label = itemLabel(entry.item);
    final library = container.read(libraryProvider.notifier);
    await reported("Couldn't delete $label", () async {
      final state = library.stateOf(entry);
      if (state is Downloaded) {
        return deleteFinished(container, overlay, entry);
      }
      final partial = state is DownloadFailed ? state.partialBytes : 0;
      if ((partial > 0 || File(entry.path).existsSync()) &&
          !await confirm(
            context,
            title: 'Remove this download?',
            message:
                '${partial > 0 ? 'The ${sizeLabel(partial)}' : 'What was'} '
                'already downloaded of $label is deleted. Try again goes on '
                'from it instead.',
            confirmLabel: 'Remove',
          )) {
        return;
      }
      final now = library.entry(entry.id);
      if (!entry.sameFile(now)) return;
      // Tried again meanwhile, and done.
      if (library.stateOf(now!) is Downloaded) {
        if (overlay.mounted) {
          await deleteFinished(container, overlay, now, meanwhile: true);
        }
        return;
      }
      await leaveOut(container, now);
      await library.removeEntries([now], unfinished: true);
    });
  }

  /// Forgets a failed copy and deletes what arrived of it, after asking.
  Future<void> discardCopy(BuildContext context, FailedCopy copy) async {
    final copies = read(peerCopiesProvider);
    if (copy.partialBytes > 0 &&
        !await confirm(
          context,
          title: 'Discard this copy?',
          message:
              'The ${sizeLabel(copy.partialBytes)} already copied of '
              '${itemLabel(copy.entry.item)} is deleted. Try again goes on '
              'from it instead.',
          confirmLabel: 'Discard',
        )) {
      return;
    }
    copies.discardFailed(copy.entry.id);
  }
}

bool _inSeason(LibraryEntry e, SeasonKey key) =>
    e.item.series?.id == key.$1 && e.item.season == key.$2;
