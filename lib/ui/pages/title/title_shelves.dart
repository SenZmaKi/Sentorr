import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/cast.dart';
import '../../../titles/paged.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/card_skeleton.dart';
import '../../components/cards/person_card.dart';
import '../../components/cards/poster_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/content_column.dart';
import '../../components/shelf.dart';
import '../../components/shelf_more.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import '../../shared/play_route.dart';
import '../../shared/layout/adaptive.dart';
import 'route_memory.dart';

/// Shared row geometry for the title page.
class TitleShelfLayout {
  TitleShelfLayout(BuildContext context, {required this.layout})
    : lines = CardLines(MediaQuery.textScalerOf(context));

  /// The size class of the title page's own box.
  final LayoutSize layout;
  final CardLines lines;

  bool get compact => layout.compact;
  double get gutter => gutterFor(layout);

  /// The page's content column; shelves pad to its side so headers align
  /// with it while tiles run to the window edge.
  ContentInsets get insets => ContentInsets(layout.size.width);

  // Large monitors grow tiles toward DESIGN's 220 nominal poster.
  double get posterWidth =>
      layout.pick(compact: 144, medium: 160, expanded: 176, large: 200);
  double get avatar =>
      layout.pick(compact: 72, medium: 88, expanded: 88, large: 96);

  /// Wider than the headshot, so names have room.
  double get personWidth => avatar + Space.s32;
  double get reviewWidth =>
      layout.pick(compact: 280, medium: 300, expanded: 320, large: 360);
}

class CastShelf extends ConsumerWidget {
  const CastShelf({
    super.key,
    required this.titleId,
    required this.cast,
    required this.layout,
  });

  final String titleId;

  /// Null while details load: headshot skeletons hold the row.
  final Paged<ImdbCredit>? cast;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = layout.avatar;
    final cast = this.cast;
    return RouteSection(
      id: 'cast',
      child: Shelf(
        icon: Icons.people_alt_outlined,
        title: 'Cast',
        count: cast?.countLabel,
        gutter: layout.insets.side,
        tileWidth: layout.personWidth,
        artworkHeight: a,
        tileHeight: a + PersonCard.textHeight(layout.lines),
        itemCount: cast == null
            ? 8
            : cast.items.length + (cast.hasMore ? 1 : 0),
        itemId: (i) => switch (cast?.items.elementAtOrNull(i)) {
          final c? => '${c.person.id}/${c.categoryId}',
          null => null,
        },
        reveal: cast != null,
        itemBuilder: (context, i) {
          if (cast == null) return PersonSkeleton(avatar: a);
          if (i == cast.items.length) {
            return ShelfMore(
              paged: cast,
              onMore: ref.read(castProvider(titleId).notifier).loadMore,
              skeleton: PersonSkeleton(avatar: a),
            );
          }
          final c = cast.items[i];
          return PersonCard(
            avatar: a,
            name: c.person.name,
            image: c.person.image,
            role: c.characters.isEmpty ? null : c.characters.join(' / '),
            onTap: () => ref.openPerson(c.person, categoryId: c.categoryId),
          );
        },
      ),
    );
  }
}

class RecommendationsShelf extends ConsumerWidget {
  const RecommendationsShelf({
    super.key,
    required this.titles,
    required this.layout,
  });

  /// Null while details load: poster skeletons hold the row.
  final List<ImdbTitle>? titles;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = layout.posterWidth;
    final titles = this.titles;
    return RouteSection(
      id: 'similar',
      child: Shelf(
        icon: Icons.movie_filter_outlined,
        title: 'More like this',
        subtitle: 'Watched by people who watched this',
        gutter: layout.insets.side,
        tileWidth: w,
        artworkHeight: w * 3 / 2,
        tileHeight: w * 3 / 2 + PosterCard.textHeight(layout.lines),
        itemCount: titles?.length ?? 8,
        itemId: (i) => titles?[i].id,
        reveal: titles != null,
        itemBuilder: (context, i) => titles == null
            ? const CardSkeleton(aspectRatio: 2 / 3)
            : titlePoster(
                titles[i],
                onOpen: () => ref.openTitle(titles[i]),
                onPlay: () => ref.playOrPickUp(titles[i]),
              ),
      ),
    );
  }
}
