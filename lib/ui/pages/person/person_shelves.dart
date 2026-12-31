import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/airing.dart';
import '../../../titles/person.dart';
import '../../components/artwork_frame.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/card_skeleton.dart';
import '../../components/cards/poster_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/interactive.dart';
import '../../components/shelf.dart';
import '../../components/shelf_more.dart';
import '../../components/skeleton.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import '../title/route_memory.dart';
import '../title/title_shelves.dart';
import 'photo_viewer.dart';

/// The titles IMDb says they are known for, each with the part they
/// played in it.
class KnownForShelf extends ConsumerWidget {
  const KnownForShelf({super.key, required this.known, required this.layout});

  /// Null while the profile loads: poster skeletons hold the row.
  final List<ImdbKnownFor>? known;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = layout.posterWidth;
    final known = this.known;
    return RouteSection(
      id: 'known',
      child: Shelf(
        itemId: (i) => known?[i].title.id,
        icon: Icons.movie_filter_outlined,
        title: 'Known for',
        gutter: layout.insets.side,
        tileWidth: w,
        artworkHeight: w * 3 / 2,
        tileHeight: w * 3 / 2 + PosterCard.textHeight(layout.lines),
        itemCount: known?.length ?? 8,
        reveal: known != null,
        itemBuilder: (context, i) {
          if (known == null) return const CardSkeleton(aspectRatio: 2 / 3);
          final k = known[i];
          final t = k.title;
          final role = k.characters.isNotEmpty
              ? k.characters.first
              : k.category;
          return titlePoster(
            t,
            lead: role == null ? null : 'as $role',
            meta: [
              if (isUpcomingTitle(t))
                MetaItem('Coming ${t.releaseYear}', icon: Icons.event_outlined)
              else if (yearLabel(t) case final year?)
                MetaItem(year),
              if (role != null) MetaItem(role),
            ],
            onOpen: () => ref.openTitle(t),
            onPlay: isUpcomingTitle(t) ? null : () => ref.playOrPickUp(t),
          );
        },
      ),
    );
  }
}

/// Photos of them: portraits, stills and events, each opening whole.
class PhotosShelf extends ConsumerWidget {
  const PhotosShelf({super.key, required this.personId, required this.layout});

  final String personId;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = ref.watch(personPhotosProvider(personId));
    final w = layout.posterWidth;
    final h = w * 4 / 3;
    return RouteSection(
      id: 'photos',
      child: Shelf(
        itemId: (i) => photos.items.elementAtOrNull(i)?.url,
        icon: Icons.photo_library_outlined,
        title: 'Photos',
        count: photos.countLabel,
        gutter: layout.insets.side,
        tileWidth: w,
        artworkHeight: h,
        tileHeight: h,
        itemCount: photos.items.length + (photos.hasMore ? 1 : 0),
        reveal: true,
        itemBuilder: (context, i) => i == photos.items.length
            ? ShelfMore(
                paged: photos,
                onMore: ref
                    .read(personPhotosProvider(personId).notifier)
                    .loadMore,
                skeleton: const Skeleton(radius: Radii.card),
              )
            : Interactive(
                borderRadius: Radii.card,
                semanticLabel: 'Open photo ${i + 1}',
                onTap: () => showPhoto(context, personId, i),
                builder: (context, s) => ArtworkFrame(
                  active: s.hovered || s.focused,
                  artwork: TitleArtwork(
                    image: photos.items[i],
                    alignment: const Alignment(0, -0.4),
                  ),
                ),
              ),
      ),
    );
  }
}
