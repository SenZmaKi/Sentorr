import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../following/auto_download_skips.dart';
import '../../library/download_review.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../media/finder.dart';
import '../../imdb/models.dart';
import '../../player/models.dart';
import '../../player/queue_builder.dart';
import '../../player/session.dart';
import '../../settings/notifier.dart';
import '../../shared/errors/error_reports.dart';
import '../../sync/copies.dart';
import '../../sync/copy_offer.dart';
import '../../sync/elsewhere.dart';
import '../../sync/peer_file.dart';
import '../../sync/service.dart';
import '../components/confirm_dialog.dart';
import 'copy_prompt.dart';
import 'open_folder.dart';
import 'stream_download_prompt.dart';
import 'play_route.dart';
import 'title_format.dart';

export 'download_manage.dart';

/// What the viewer can do with an item's download, wherever it shows.
extension DownloadActions on WidgetRef {
  /// Offers the playing or cached torrent first, then a paired copy when
  /// [offerCopy] permits. Otherwise starts the normal torrent review.
  Future<void> download(
    BuildContext context,
    PlaybackItem item, {
    bool offerCopy = true,
  }) async {
    final overlay = Navigator.of(context, rootNavigator: true).context;
    final copies = read(peerCopiesProvider);
    // Asked for by hand, so no longer one to leave out.
    unawaited(read(autoDownloadSkipsProvider).remove(item.id));
    final reviews = read(downloadReviewsProvider.notifier);
    final lookup = read(mediaFinderProvider).download(item, peers: offerCopy);
    if (lookup == null) return;
    // Shown at once: checking for cached and paired copies can take a while.
    final lookups = read(downloadLookupProvider.notifier)..start(item.id);
    var reviewing = false;
    void search() {
      reviewing = true;
      _reviewed(
        reviews
            .review(
              [item],
              resolution: lookup.torrents,
              searchCancel: lookup.searchCancel,
            )
            .whenComplete(lookup.close),
        () => "Couldn't download ${itemLabel(item)}",
      );
    }

    try {
      final local = await lookup.local;
      if (!overlay.mounted) return;
      if (local != null) {
        final choice = await askToSaveStream(
          overlay,
          local.torrent,
          playing: local.playing,
          item: itemLabel(item),
        );
        if (choice == null) return;
        if (choice == StreamDownloadChoice.search) return search();
        lookup.searchCancel.cancel('Saving local data');
        if (!await local.save()) {
          ErrorReports.report(
            "Couldn't save ${itemLabel(item)}",
            'The cached data is no longer available. Use Download again to search.',
          );
        }
        return;
      }
      final peer = await lookup.peer;
      if (!overlay.mounted) return;
      if (peer != null && !peer.isEmpty) {
        final choice = await askToCopy(overlay, peer);
        if (choice == null) return;
        if (choice == CopyChoice.copy) return copies.start(peer);
      }
      search();
    } catch (error) {
      ErrorReports.report("Couldn't download ${itemLabel(item)}", error);
    } finally {
      lookups.end(item.id);
      if (!reviewing) lookup.close();
    }
  }

  /// Finds torrents for every aired episode of [series]' [season] not
  /// downloaded yet and queues them. Episodes paired devices have can be
  /// copied from them instead, the rest downloaded. Without the review or
  /// that offer to confirm it, asks first, since a season can be many
  /// gigabytes.
  Future<void> downloadSeason(
    BuildContext context,
    ImdbTitle series,
    int season,
  ) async {
    final copies = read(peerCopiesProvider);
    final reviews = read(downloadReviewsProvider.notifier);
    String? note;
    final offer = copies.offer(
      (i) => i.series?.id == series.id && i.season == season,
    );
    if (!offer.isEmpty) {
      final choice = await askToCopy(
        context,
        offer,
        rest: 'the rest of season $season',
      );
      if (choice == null) return;
      // Copying first leaves those episodes out of what is searched.
      if (choice == CopyChoice.copy) {
        copies.start(offer);
        note = copyingNote(offer.copies.length, 'episode');
      }
    } else if (!read(settingsProvider).downloads.reviewMatches &&
        !await confirm(
          context,
          title: 'Download season $season?',
          message:
              'Every aired episode of ${series.title} season $season that '
              "isn't downloaded yet will be queued.",
          confirmLabel: 'Download',
        )) {
      return;
    }
    _reviewed(
      reviews.reviewSeason(series, season, note: note),
      () => "Couldn't download ${series.title} season $season",
    );
  }

  /// Plays [held] from its device at once: the viewer chose it, so there
  /// is no offer to stream instead, and no cached stream here wins over it.
  void playElsewhere(Elsewhere held) {
    final media = held.media;
    read(playerSessionProvider.notifier).play(
      requestFor(held.item),
      source: media == null
          ? null
          : peerFileForOffer(
              read(syncServiceProvider),
              held.deviceId,
              held.device,
              media,
            ),
    );
  }

  /// Copies [held]'s finished file from its device without asking.
  void copyHere(Elsewhere held) {
    if (held.media case final media?) {
      read(peerCopiesProvider).start(
        CopyOffer([
          (deviceId: held.deviceId, deviceName: held.device, media: media),
        ]),
      );
    }
  }

  void _reviewed(Future<void> review, String Function() title) => unawaited(
    review.catchError((Object error) => ErrorReports.report(title(), error)),
  );

  void showDownload(LibraryEntry entry) =>
      unawaited(openFolder(p.dirname(entry.path)));

  void playDownload(LibraryEntry entry) => playItem(entry.item);
}

/// How lists and dialogs name [item], e.g. `Severance S1 E2`.
String itemLabel(PlaybackItem item) => item.series == null
    ? item.name
    : '${item.series!.title} '
          '${episodeCode(item.season, item.episode)}';

/// Told in a review whose first [n] copies already run.
String copyingNote(int n, String noun) =>
    '$n $noun${n == 1 ? ' is' : 's are'} already copying from a paired '
    'device. Cancelling this leaves ${n == 1 ? 'it' : 'them'} running.';
