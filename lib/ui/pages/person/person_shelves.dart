import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/card_skeleton.dart';
import '../../components/cards/poster_card.dart';
import '../../components/cards/title_poster.dart';
import '../../components/shelf.dart';
import '../../components/surface.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import '../title/title_shelves.dart';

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
    return Shelf(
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
        final role = k.characters.isNotEmpty ? k.characters.first : k.category;
        return titlePoster(
          t,
          lead: role == null ? null : 'as $role',
          meta: [
            if (yearLabel(t) case final year?) MetaItem(year),
            if (role != null) MetaItem(role),
          ],
          onOpen: () => ref.openTitle(t),
          onPlay: () => ref.playOrPickUp(t),
        );
      },
    );
  }
}

/// Photos of them: portraits, stills and events.
class PhotosShelf extends StatelessWidget {
  const PhotosShelf({
    super.key,
    required this.photos,
    required this.total,
    required this.layout,
  });

  final List<ImdbImage> photos;
  final int? total;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context) {
    final w = layout.posterWidth;
    final h = w * 4 / 3;
    return Shelf(
      icon: Icons.photo_library_outlined,
      title: 'Photos',
      count: total == null ? null : compactCount(total!),
      gutter: layout.insets.side,
      tileWidth: w,
      artworkHeight: h,
      tileHeight: h,
      itemCount: photos.length,
      reveal: true,
      itemBuilder: (context, i) => DepthBox(
        style: context.depth.of(SurfaceDepth.raised),
        radius: Radii.card,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Radii.card),
          child: TitleArtwork(
            image: photos[i],
            alignment: const Alignment(0, -0.4),
          ),
        ),
      ),
    );
  }
}
