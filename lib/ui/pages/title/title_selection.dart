import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/models.dart';
import '../../../collections/watched.dart';
import '../../../following/models.dart';
import '../../../imdb/models.dart';
import '../../../library/download_review.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../lists/mark_watched.dart';
import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../../player/models.dart';
import '../../../settings/notifier.dart';
import '../../../shared/errors/error_reports.dart';
import '../../../sync/copies.dart';
import '../../../titles/airing.dart';
import '../../components/confirm_dialog.dart';
import '../../components/preview_sheet.dart';
import '../../components/selection/selection.dart';
import '../../shared/copy_prompt.dart';
import '../../shared/download_removal.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/selection_downloads.dart';
import '../../shared/title_format.dart';

/// The episodes of a season that can be selected: numbered ones that aired.
List<PlaybackItem> episodeChoices(
  ImdbTitle series,
  int season,
  List<ImdbEpisode> episodes,
) => [
  for (final e in episodes)
    if (e.episodeNumber != null && !isUpcoming(e))
      PlaybackItem.episode(series, e, season: season),
];

/// What can be done with the episodes [ids] of [choices].
/// [preview] is an episode's card: on touch the long press that opens it
/// elsewhere selects here, so one selected offers it instead.
List<SelectionAction> episodeSelectionActions(
  WidgetRef ref,
  ImdbTitle series,
  List<PlaybackItem> choices,
  Set<String> ids, {
  required WidgetBuilder? Function(String id) preview,
}) {
  final picked = [
    for (final item in choices)
      if (ids.contains(item.id)) item,
  ];
  if (picked.isEmpty) return const [];
  final refs = [for (final item in picked) refOf(item)];
  final seen = [
    for (final e in refs)
      if (ref.watch(episodeSeenProvider((series.id, e)))) e,
  ];
  final unseen = [
    for (final e in refs)
      if (!seen.contains(e)) e,
  ];
  final only = refs.length == 1 ? refs.single : null;
  SelectionAction marking(
    String label,
    IconData icon,
    Future<void> Function(WatchedMarker marker) mark, {
    String state = 'watched',
  }) => SelectionAction(
    label,
    icon: icon,
    run: (context) async {
      final marker = ref.read(watchedMarkerProvider);
      unawaited(
        reported("Couldn't mark ${series.title} $state", () => mark(marker)),
      );
      return true;
    },
  );
  String some(int n) => n == refs.length ? '' : '$n ';
  return [
    ..._download(ref, picked, 'episode'),
    if (unseen.isNotEmpty)
      marking(
        'Mark ${some(unseen.length)}watched',
        Icons.done_rounded,
        (marker) => marker.mark(series, unseen),
      ),
    // For catching the app up with what was seen elsewhere.
    if (only case (:final id, :final season?, :final episode?)
        when season > 0 && unseen.isNotEmpty && id != choices.first.id)
      marking(
        'Mark watched up to ${episodeCode(season, episode)}',
        Icons.done_all_rounded,
        (marker) =>
            marker.markThrough(series, (season: season, episode: episode)),
      ),
    if (seen.isNotEmpty)
      marking(
        'Mark ${some(seen.length)}unwatched',
        Icons.remove_done_rounded,
        (marker) => marker.unmark(series, seen),
        state: 'unwatched',
      ),
    ...removalSelectionActions(ref, ids),
    if (picked.length == 1 && ref.context.input.isTouch)
      if (preview(picked.single.id) case final card?)
        SelectionAction(
          'Details',
          icon: Icons.info_outline_rounded,
          run: (context) async {
            await showPreviewSheet(context, preview: card);
            return false;
          },
        ),
  ];
}

/// What can be done with the movies [ids] of [collection].
List<SelectionAction> movieSelectionActions(
  WidgetRef ref,
  MovieCollection collection,
  Set<String> ids,
) {
  final picked = [
    for (final t in collection.out)
      if (ids.contains(t.id)) t,
  ];
  final unseen = [
    for (final t in picked)
      if (!ref.watch(movieSeenProvider(t.id))) t,
  ];
  return [
    ..._download(ref, [
      for (final t in picked) PlaybackItem(title: t),
    ], 'movie'),
    if (unseen.isNotEmpty)
      SelectionAction(
        unseen.length == picked.length
            ? 'Mark watched'
            : 'Mark ${unseen.length} watched',
        icon: Icons.done_all_rounded,
        run: (context) async {
          final lists = ref.read(watchListsProvider.notifier);
          unawaited(
            reported("Couldn't mark these movies watched", () async {
              for (final t in unseen) {
                await lists.set(t, WatchStatus.completed);
              }
            }),
          );
          return true;
        },
      ),
    ...removalSelectionActions(ref, ids),
  ];
}

/// Downloading those of [items] not here or on their way; [noun] names one.
List<SelectionAction> _download(
  WidgetRef ref,
  List<PlaybackItem> items,
  String noun,
) {
  final wanted = [
    for (final item in items)
      if (ref.watch(offlineStateProvider(item.id))
          case NotDownloaded() || DownloadFailed())
        item,
  ];
  if (wanted.isEmpty) return const [];
  return [
    SelectionAction(
      wanted.length == items.length ? 'Download' : 'Download ${wanted.length}',
      icon: Icons.download_rounded,
      run: (context) => _downloadAll(context, wanted, noun),
    ),
  ];
}

/// Offers what paired devices have, then finds torrents for the rest in
/// one review. Asks first when neither of those will.
Future<bool> _downloadAll(
  BuildContext context,
  List<PlaybackItem> items,
  String noun,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final copies = container.read(peerCopiesProvider);
  final ids = {for (final item in items) item.id};
  final what = '${items.length} $noun${items.length == 1 ? '' : 's'}';
  final offer = copies.offer((i) => ids.contains(i.id));
  if (!offer.isEmpty) {
    final choice = await askToCopy(
      context,
      offer,
      rest: offer.copies.length < items.length
          ? 'the rest of what you selected'
          : null,
    );
    if (choice == null) return false;
    // Copying first leaves those out of what is searched.
    if (choice == CopyChoice.copy) copies.start(offer);
  } else if (items.length > 1 &&
      !container.read(settingsProvider).downloads.reviewMatches &&
      !await confirm(
        context,
        title: 'Download $what?',
        message: "Those that aren't downloaded yet will be queued.",
        confirmLabel: 'Download',
        destructive: false,
      )) {
    return false;
  }
  // Leaves out any that got here, or on their way, meanwhile.
  unawaited(
    container
        .read(downloadReviewsProvider.notifier)
        .review(items)
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) =>
              ErrorReports.report("Couldn't download $what", error, stack),
        ),
  );
  return true;
}
