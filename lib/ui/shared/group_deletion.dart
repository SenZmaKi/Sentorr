import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../downloads/manager.dart';
import '../../downloads/queue.dart';
import '../../library/download_review.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../library/pending_downloads.dart';
import '../../library/season_download.dart';
import '../../player/models.dart';
import '../../sync/copies.dart';
import '../../titles/episodes.dart';
import '../components/confirm_dialog.dart';
import '../pages/downloads/transfer_facts.dart';
import 'download_removal.dart';
import 'title_format.dart';

/// Deleting a season's or collection's downloads together, finished ones
/// included, where cancelling them keeps those.
extension GroupDeletion on WidgetRef {
  /// Deletes every download of the season [key] of the series [name] after
  /// asking, stopping what is still on its way.
  Future<void> deleteSeason(
    BuildContext context,
    SeasonKey key, {
    required String name,
  }) async {
    final (seriesId, season) = key;
    final container = ProviderScope.containerOf(context, listen: false);
    bool wanted(PlaybackItem i) =>
        i.series?.id == seriesId && i.season == season;
    if (!await _confirmed(
      context,
      container,
      wanted,
      title: 'Delete season $season?',
      name: '$name season $season',
      noun: 'episode',
      confirmLabel: 'Delete season',
    )) {
      return;
    }
    await reported("Couldn't delete $name season $season", () async {
      final unfinished = _onTheWay(container, wanted);
      final reviews = container.read(downloadReviewsProvider.notifier);
      final seasons = container.read(seasonDownloadsProvider);
      final working =
          unfinished.isNotEmpty ||
          seasons.contains(key) ||
          reviews.forSeason(seriesId, season) != null;
      reviews.cancelSeason(seriesId, season);
      container.read(seasonDownloadsProvider.notifier).cancel(seriesId, season);
      container
          .read(pendingDownloadsProvider.notifier)
          .cancelSeason(seriesId, season);
      // Refuses episodes still being queued. A season with nothing on its
      // way is not marked: that would also refuse new episodes as they air.
      if (working) {
        await container
            .read(downloadQueueProvider)
            .cancelBatch(
              '$seriesId:season:$season',
              itemIds: {for (final e in unfinished) e.downloadId},
            );
      }
      await _delete(container, wanted);
    });
  }

  /// Deletes every download of [movies], the collection [name], after
  /// asking, stopping what is still on its way.
  Future<void> deleteCollection(
    BuildContext context,
    String name,
    Set<String> movies,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    bool wanted(PlaybackItem i) => movies.contains(i.id);
    if (!await _confirmed(
      context,
      container,
      wanted,
      title: 'Delete collection?',
      name: name,
      noun: 'movie',
      confirmLabel: 'Delete collection',
    )) {
      return;
    }
    await reported("Couldn't delete $name", () async {
      container.read(downloadReviewsProvider.notifier).cancelItems(movies);
      final pending = container.read(pendingDownloadsProvider).values.toList();
      for (final p in pending) {
        if (wanted(p.item)) p.cancel();
      }
      await _delete(container, wanted);
    });
  }
}

typedef _Wanted = bool Function(PlaybackItem item);

/// The library's downloads and the copies of [wanted] items not finished.
List<LibraryEntry> _onTheWay(ProviderContainer container, _Wanted wanted) {
  final library = container.read(libraryProvider.notifier);
  return [
    for (final c in container.read(copyingProvider).values)
      if (wanted(c.entry.item)) c.entry,
    for (final e in container.read(libraryProvider))
      if (wanted(e.item) && library.stateOf(e) is Downloading) e,
  ];
}

/// Says what goes: how many, how large, and what stops with them.
Future<bool> _confirmed(
  BuildContext context,
  ProviderContainer container,
  _Wanted wanted, {
  required String title,
  required String name,
  required String noun,
  required String confirmLabel,
}) {
  final library = container.read(libraryProvider.notifier);
  final downloads = {
    for (final d in container.read(downloadQueueProvider).items) d.id: d,
  };
  final entries = [
    for (final e in container.read(libraryProvider))
      if (wanted(e.item)) e,
  ];
  final finished = [
    for (final e in entries)
      if (library.stateOf(e) is Downloaded) e,
  ];
  final bytes = finished.fold(
    0,
    (sum, e) => sum + sizeOf(e, downloads[e.downloadId], library.stateOf(e)),
  );
  final moving = _onTheWay(container, wanted);
  final n = finished.length, m = moving.length;
  return confirm(
    context,
    title: title,
    message: [
      '$n downloaded $noun${n == 1 ? '' : 's'} of $name'
          '${bytes > 0 ? ' (${sizeLabel(bytes)})' : ''} will be removed from '
          'this device. You can still stream ${n == 1 ? 'it' : 'them'}.',
      if (m > 0)
        '$m still downloading ${m == 1 ? 'is' : 'are'} stopped and deleted '
            'too.',
      if ([...entries, ...moving].any((e) => e.automatic))
        'Those that downloaded on their own will not do so again.',
    ].join(' '),
    confirmLabel: confirmLabel,
  );
}

/// Deletes [wanted] items' copies and downloads as they now are: some may
/// have finished or been queued while the viewer was asked.
Future<void> _delete(ProviderContainer container, _Wanted wanted) async {
  final copies = container.read(peerCopiesProvider);
  for (final c in container.read(copyingProvider).values.toList()) {
    if (!wanted(c.entry.item)) continue;
    await leaveOut(container, c.entry);
    await copies.cancel(c.entry.id);
  }
  await deleteEntries(container, [
    for (final e in container.read(libraryProvider))
      if (wanted(e.item)) e,
  ]);
}
