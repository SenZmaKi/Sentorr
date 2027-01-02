import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/continue_rows.dart';
import '../../../home/downloaded.dart';
import '../../../shared/net/online.dart';
import '../../../titles/pick_up.dart';
import '../../../watching/models.dart';
import '../../../imdb/models.dart';
import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../components/app_shell.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/confirm_dialog.dart';
import '../../components/cards/resume_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/title_format.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_icons.dart';
import '../../shared/title_route.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/play_route.dart';
import '../lists/list_sections.dart';
import 'async_shelf.dart';
import 'home_layout.dart';
import 'continue_pending_card.dart';
import 'continue_removal.dart';
import 'tv/billboard_info.dart';
import 'tv/item_preview.dart';

WidgetBuilder _preview(WidgetRef ref, ImdbTitle t) =>
    (_) => PickUpPreview(
      title: t,
      onOpen: () => ref.openTitle(t),
      onPlay: () => ref.playOrPickUp(t),
    );

/// Where the viewer is with [row], for a television's billboard and preview.
List<MetaItem> _facts(ContinueRow row) => [
  if (row.collection case final collection?)
    MetaItem('Next in $collection', icon: Icons.video_library_outlined)
  else if (row.entry case final entry? when entry.position > Duration.zero)
    MetaItem(
      '${stampLabel(entry.remaining)} left',
      icon: Icons.timelapse_rounded,
    )
  else
    const MetaItem('Up next', icon: Icons.skip_next_rounded),
];

/// Takes [row] off the shelf once confirmed. The next movie of a collection
/// has no progress to keep, so it is dropped instead.
Future<void> _remove(
  BuildContext context,
  WidgetRef ref,
  ContinueRow row,
  WatchEntry entry,
) async {
  final show = entry.series ?? entry.title;
  if (row.collection == null) {
    return removeFromContinue(context, ref, [
      entry.key,
    ], title: 'Remove ${show.title} from Continue watching?');
  }
  final ok = await confirm(
    context,
    title: 'Not watching ${show.title}?',
    message:
        'It moves to your Dropped list, and the rest of '
        '${row.collection} is no longer suggested.',
    confirmLabel: 'Drop',
  );
  if (ok) {
    await ref.read(watchListsProvider.notifier).set(show, WatchStatus.dropped);
  }
}

/// What the viewer can pick back up. [gutter] and [top] place it inside a
/// narrower column; [editable] lets each started item be removed, or all.
class ContinueWatchingShelf extends ConsumerWidget {
  const ContinueWatchingShelf({
    super.key,
    this.gutter,
    this.top = Space.s40,
    this.editable = false,
  });

  final double? gutter;
  final double top;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineProvider);
    final remote = context.input == InputMode.remote;
    final rows = [
      for (final row in ref.watch(continueRowsProvider))
        // Offline, only what plays from this device or one nearby.
        if (online ||
            (row.entry != null &&
                ref.watch(playableOfflineProvider(row.entry!.id))))
          row,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return AsyncShelf<ContinueRow>(
      icon: Icons.history_rounded,
      title: 'Continue watching',
      count: (n) => '$n to continue',
      items: AsyncData(rows),
      spec: HomeLayout.of(context).resume,
      gutter: gutter,
      top: top,
      // A remote going up to this row is after its tiles, not the header.
      action: editable
          ? _ClearShelf(rows)
          : remote
          ? null
          : const _OpenHistory(),
      onRetry: () => ref.invalidate(continueRowsProvider),
      idOf: (row) => row.title.id,
      infoOf: (row, _) => switch (row.entry) {
        null => BillboardInfo.title(row.title),
        final entry => BillboardInfo.item(
          entry.item,
          facts: [..._facts(row), const MetaItem('Hold Select for more')],
        ),
      },
      cardBuilder: (_, row, _) {
        final entry = row.entry;
        if (entry == null) {
          return ContinuePendingCard(
            key: ValueKey(row.title.id),
            title: row.title,
            onRetry: row.error == null
                ? null
                : () => ref.invalidate(pickUpProvider(row.title.id)),
          );
        }
        final show = entry.series ?? entry.title;
        void remove() => _remove(context, ref, row, entry);
        return ResumeCard(
          key: ValueKey(entry.key),
          title: show.title,
          titleLink: TitleLink(
            title: show,
            season: entry.season,
            child: CardTitle(show.title, large: true),
          ),
          metaLink: entry.isEpisode
              ? TitleLink(
                  title: show,
                  season: entry.season,
                  episode: ImdbEpisode(
                    title: entry.title,
                    seasonNumber: entry.season,
                    episodeNumber: entry.episode,
                  ),
                  child: MetaLine([MetaItem(entry.title.title)]),
                )
              : row.collection == null
              ? null
              : TitleLink(
                  title: show,
                  section: TitleSection.collection,
                  child: MetaLine([
                    MetaItem(
                      'Next in ${row.collection}',
                      icon: Icons.video_library_outlined,
                    ),
                  ]),
                ),
          meta: [
            if (entry.isEpisode)
              MetaItem(entry.title.title)
            else if (row.collection case final collection?)
              MetaItem(
                'Next in $collection',
                icon: Icons.video_library_outlined,
              )
            else ...[
              MetaItem(kindLabel(show), icon: kindIcon(show)),
              if (show.genres.isNotEmpty)
                MetaItem(show.genres.take(2).join(', ')),
            ],
          ],
          chip: entry.isEpisode
              ? episodeCode(entry.season, entry.episode)
              : kindLabel(show),
          chipIcon: kindIcon(show),
          nextEpisode: entry.position == Duration.zero,
          nextLabel: entry.isEpisode ? 'Next episode' : 'Next movie',
          progress: entry.progress,
          position: entry.position,
          runtime: entry.duration,
          artwork: TitleBackdrop(title: show, waitForBackdrop: true),
          onTap: () => ref.resume(entry),
          onRemove: editable ? remove : null,
          preview: remote
              ? (_) => ItemPreview(
                  item: entry.item,
                  facts: _facts(row),
                  playLabel: entry.position == Duration.zero
                      ? 'Play'
                      : 'Resume',
                  onPlay: () => ref.resume(entry),
                  onRemove: remove,
                )
              : entry.isEpisode
              ? null
              : _preview(ref, show),
        );
      },
    );
  }
}

/// From what is under way to everything watched.
class _OpenHistory extends ConsumerWidget {
  const _OpenHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) => SButton.ghost(
    label: 'History',
    onPressed: () {
      ref.read(listsSectionProvider.notifier).pick(ListsSection.history);
      ref.read(appDestinationProvider.notifier).go(AppDestination.lists);
    },
  );
}

/// Takes everything off the shelf once confirmed; an icon on phones, where
/// the row's header has no room for words.
class _ClearShelf extends ConsumerWidget {
  const _ClearShelf(this.rows);

  final List<ContinueRow> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void clear() => removeFromContinue(context, ref, [
      for (final row in rows) row.title.id,
    ], title: 'Clear Continue watching?');
    return context.screen.compact
        ? SIconButton(
            icon: Icons.clear_all_rounded,
            tooltip: 'Clear all',
            onPressed: clear,
          )
        : SButton.ghost(label: 'Clear all', onPressed: clear);
  }
}
