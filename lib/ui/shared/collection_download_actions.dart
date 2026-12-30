import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../collections/models.dart';
import '../../downloads/manager.dart';
import '../../downloads/queue.dart';
import '../../library/download_review.dart';
import '../../player/models.dart';
import '../../settings/notifier.dart';
import '../../shared/errors/error_reports.dart';
import '../../sync/copies.dart';
import '../components/confirm_dialog.dart';
import 'copy_prompt.dart';
import 'download_actions.dart';
import 'download_removal.dart';

/// What the viewer can do with a collection's downloads together, as
/// DownloadActions does for a season's.
extension CollectionDownloadActions on WidgetRef {
  /// Finds torrents for every released movie of [collection] not downloaded
  /// yet and queues them. Movies paired devices have can be copied instead.
  /// Asks first when neither that offer nor the review will.
  Future<void> downloadCollection(
    BuildContext context,
    MovieCollection collection,
  ) async {
    final reviews = read(downloadReviewsProvider.notifier);
    final copies = read(peerCopiesProvider);
    String? note;
    final offer = copies.offer((i) => collection.released.contains(i.id));
    if (!offer.isEmpty) {
      final choice = await askToCopy(
        context,
        offer,
        rest: 'the rest of the collection',
      );
      if (choice == null) return;
      // Copying first leaves those movies out of what is searched.
      if (choice == CopyChoice.copy) {
        copies.start(offer);
        note = copyingNote(offer.copies.length, 'movie');
      }
    } else if (!read(settingsProvider).downloads.reviewMatches &&
        !await confirm(
          context,
          title: 'Download collection?',
          message:
              'Every released movie of ${collection.name} that '
              "isn't downloaded yet will be queued.",
          confirmLabel: 'Download',
          destructive: false,
        )) {
      return;
    }
    unawaited(
      reviews
          .review([
            for (final t in collection.out) PlaybackItem(title: t),
          ], note: note)
          .then<void>(
            (_) {},
            onError: (Object error) => ErrorReports.report(
              "Couldn't download ${collection.name}",
              error,
            ),
          ),
    );
  }

  /// Pauses or resumes the [downloadIds] of collection [id] in one step, so
  /// a queued movie does not take a paused one's slot.
  Future<void> pauseCollection(
    int id,
    Set<String> downloadIds,
    bool pause,
  ) async {
    final queue = read(downloadQueueProvider);
    final batch = 'collection:$id';
    try {
      pause
          ? await queue.pauseBatch(batch, itemIds: downloadIds)
          : await queue.resumeBatch(batch, itemIds: downloadIds);
    } catch (error) {
      ErrorReports.report("Couldn't update collection downloads", error);
    }
  }

  /// Stops finding, copying and downloading [movies] of the collection
  /// [name] after asking; finished files stay.
  Future<void> cancelCollection(
    BuildContext context,
    String name,
    Set<String> movies,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await confirm(
      context,
      title: 'Cancel collection?',
      message:
          'Stops downloading $name and finding its remaining movies, and '
          'deletes partly downloaded files. Finished movies are kept.',
      confirmLabel: 'Cancel collection',
      cancelLabel: 'Keep downloading',
    )) {
      return;
    }
    await reported("Couldn't cancel collection downloads", () async {
      container.read(downloadReviewsProvider.notifier).cancelItems(movies);
      await cancelGroup(container, (e) => movies.contains(e.id));
    });
  }
}
