import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/catalog_rows.dart';
import '../../../home/more_like.dart';
import '../../../imdb/models.dart';
import '../../../search/notifier.dart';
import '../../components/app_shell.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/poster_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/list_badge.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import '../../shared/play_route.dart';
import 'async_shelf.dart';
import 'home_layout.dart';
import 'tv/billboard_info.dart';

IconData _rowIcon(CatalogRow row) => switch (row) {
  CatalogRow.trending => Icons.trending_up_rounded,
  CatalogRow.newReleases => Icons.fiber_new_outlined,
  CatalogRow.popularSeries => Icons.live_tv_outlined,
  CatalogRow.popularMovies => Icons.movie_outlined,
  CatalogRow.topRated => Icons.workspace_premium_outlined,
  CatalogRow.action => Icons.local_fire_department_outlined,
  CatalogRow.comedy => Icons.sentiment_very_satisfied_outlined,
  CatalogRow.sciFi => Icons.rocket_launch_outlined,
  CatalogRow.animation => Icons.animation_rounded,
  CatalogRow.horror => Icons.water_drop_outlined,
};

PosterCard _poster(WidgetRef ref, ImdbTitle t, {String? lead}) => titlePoster(
  t,
  lead: lead,
  onOpen: () => ref.openTitle(t),
  onPlay: () => ref.playOrPickUp(t),
);

WidgetBuilder _preview(WidgetRef ref, ImdbTitle t) =>
    (_) => PickUpPreview(
      title: t,
      onOpen: () => ref.openTitle(t),
      onPlay: () => ref.playOrPickUp(t),
    );

class CatalogShelf extends ConsumerWidget {
  const CatalogShelf(this.row, {super.key});

  final CatalogRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = HomeLayout.of(context);
    final ranked = row == CatalogRow.trending;
    return AsyncShelf<ImdbTitle>(
      icon: _rowIcon(row),
      title: row.title,
      subtitle: layout.tv ? null : row.subtitle,
      items: ref.watch(catalogRowProvider(row)),
      spec: ranked ? layout.ranked : layout.poster,
      onRetry: () => ref.invalidate(catalogRowProvider(row)),
      idOf: (t) => t.id,
      infoOf: (t, i) => BillboardInfo.title(
        t,
        lead: ranked
            ? MetaItem('#${i + 1} this week', icon: Icons.trending_up_rounded)
            : null,
      ),
      action: switch (row.search) {
        final query? => SButton.ghost(
          label: 'See all',
          onPressed: () {
            ref.read(searchProvider.notifier).update((_) => query);
            ref.read(appDestinationProvider.notifier).go(AppDestination.search);
          },
        ),
        null => null,
      },
      cardBuilder: (context, t, i) => switch (row) {
        // The chart reads as a chart: each poster carries its position.
        CatalogRow.trending => RankedPosterCard(
          rank: i + 1,
          posterWidth: layout.posterWidth,
          card: _poster(ref, t, lead: 'Number ${i + 1} trending'),
        ),
        // Acclaim rows lead with the score and how many people gave it.
        CatalogRow.topRated => PosterCard(
          title: t.title,
          meta: [
            if (t.rating != null)
              MetaItem(
                t.rating!.toStringAsFixed(1),
                icon: Icons.star_rounded,
                technical: true,
              ),
            if (t.voteCount != null)
              MetaItem(
                compactCount(t.voteCount!),
                icon: Icons.people_alt_outlined,
                technical: true,
              ),
          ],
          artwork: TitleArtwork(image: t.poster),
          stamp: ListBadge(titleId: t.id, compact: true),
          semanticLabel: describeTitle(t),
          onTap: () => ref.openTitle(t),
          onPlay: () => ref.playOrPickUp(t),
          preview: _preview(ref, t),
        ),
        _ => _poster(ref, t),
      },
    );
  }
}

/// Recommendations from one title the viewer watched lately, drawn anew
/// each launch.
class MoreLikeShelf extends ConsumerWidget {
  const MoreLikeShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seed = ref.watch(moreLikeSeedProvider);
    if (seed == null) return const SizedBox.shrink();
    return AsyncShelf<ImdbTitle>(
      icon: Icons.auto_awesome_outlined,
      title: 'More like ${seed.title}',
      subtitleLink: TitleLink(
        title: seed,
        child: Text(
          'Because you watched ${seed.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.type.bodySmall.copyWith(
            color: context.colors.foregroundMuted,
          ),
        ),
      ),
      items: ref.watch(moreLikeProvider),
      spec: HomeLayout.of(context).poster,
      onRetry: () => ref.invalidate(moreLikeProvider),
      idOf: (t) => t.id,
      infoOf: (t, _) => BillboardInfo.title(t),
      cardBuilder: (context, t, _) => _poster(ref, t),
    );
  }
}
