import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/app_image.dart';
import '../../components/artwork_frame.dart';
import '../../components/title_artwork.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';

/// Posters behind the hero: what they are known for, then their most
/// voted other work, without repeats.
List<ImdbTitle> knownPosters(ImdbPersonDetails? d) {
  if (d == null) return const [];
  final seen = <String>{};
  final byVotes = [
    ...d.credits,
  ]..sort((a, b) => (b.title.voteCount ?? 0).compareTo(a.title.voteCount ?? 0));
  return [
    for (final t in [
      ...d.knownFor.map((k) => k.title),
      ...byVotes.map((c) => c.title),
    ])
      if (t.poster != null && seen.add(t.id)) t,
  ].take(10).toList();
}

/// Full-height posters packed from the right edge, where the copy is not.
class PosterWall extends StatelessWidget {
  const PosterWall({super.key, required this.titles});

  final List<ImdbTitle> titles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxHeight * 2 / 3;
        final fit = (box.maxWidth / width).ceil();
        return ExcludeSemantics(
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerRight,
              maxWidth: double.infinity,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final t in titles.take(fit).toList().reversed)
                    SizedBox(
                      width: width,
                      height: box.maxHeight,
                      child: TitleArtwork(image: t.poster),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Their headshot, as a title's poster stands beside its hero's copy.
class PersonPortrait extends StatelessWidget {
  const PersonPortrait({
    super.key,
    required this.image,
    required this.width,
    this.rank,
  });

  final ImdbImage? image;
  final double width;

  /// STARmeter rank, worn like a title's rating.
  final int? rank;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: ArtworkFrame(
          active: false,
          artwork: image == null
              ? const ArtworkPlaceholder(icon: Icons.person_outline_rounded)
              : TitleArtwork(image: image, alignment: const Alignment(0, -0.6)),
          decorations: [
            if (rank case final rank?)
              Positioned(
                right: Space.s8,
                top: Space.s8,
                child: Tooltip(
                  message: 'IMDb popularity rank',
                  child: Semantics(
                    label: 'Ranked $rank in IMDb popularity',
                    excludeSemantics: true,
                    child: OverlayBadge(
                      '#${groupedCount(rank)}',
                      icon: Icons.trending_up_rounded,
                      technical: true,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
