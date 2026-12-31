import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/artwork_frame.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'person_hero_copy.dart';
import 'person_portrait.dart';

/// The person in front of their work: a wall of the posters they are
/// known for behind their headshot, name, life facts, awards and the
/// opening of their biography. Renders from the credit that opened it at once; [details]
/// fill in the rest as they arrive.
class PersonHero extends StatelessWidget {
  const PersonHero({
    super.key,
    required this.person,
    required this.onBack,
    this.details,
    this.loading = false,
    this.onFilmography,
    this.onBiography,
    this.onImdb,
  });

  final ImdbPerson person;
  final ImdbPersonDetails? details;
  final bool loading;
  final VoidCallback onBack;

  /// Scrolls to the filmography; null until there is one.
  final VoidCallback? onFilmography;

  /// Opens the full biography and personal details; null until loaded.
  final VoidCallback? onBiography;
  final VoidCallback? onImdb;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final layout = LayoutSize(box.biggest);
        final wide = layout.expanded;
        final pad = layout.pick(
          compact: Space.s16,
          medium: Space.s24,
          expanded: Space.s48,
        );
        final portrait = context.screen.short
            ? null
            : layout.pick<double?>(compact: null, medium: 160, expanded: 200);
        return HeroFrame(
          background: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: OverlayColors.artworkBase),
              PosterWall(titles: knownPosters(details)),
              const ArtworkFade(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 1],
              ),
              if (wide)
                const ArtworkFade(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  stops: [0.2, 0.85],
                  colors: [Color(0x33000000), OverlayColors.artworkBase],
                ),
            ],
          ),
          leading: ImageOverlayContext(
            child: OverlayIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: onBack,
            ),
          ),
          child: ImageOverlayContext(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                pad,
                HeroFrame.topPad(context, box.maxWidth),
                pad,
                pad,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (portrait != null) ...[
                    Reveal(
                      child: PersonPortrait(
                        image: details?.image ?? person.image,
                        rank: details?.meterRank,
                        width: portrait,
                      ),
                    ),
                    SizedBox(width: wide ? Space.s32 : Space.s24),
                  ],
                  Expanded(
                    child: PersonHeroCopy(
                      hero: this,
                      wide: wide,
                      compact: layout.compact,
                      portrait: portrait == null,
                    ),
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
