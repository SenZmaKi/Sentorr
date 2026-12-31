import 'package:flutter/material.dart';

import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../shared/theme/theme.dart';
import 'about_title.dart';
import 'title_hero.dart';

/// The title hero's words and actions on a television: only what one
/// decides on, with the rest behind About.
class TitleHeroTv extends StatelessWidget {
  const TitleHeroTv({super.key, required this.hero});

  final TitleHero hero;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final t = hero.title;
    final plot = t.plot ?? '';
    final parts = [
      Text(
        t.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: type.headline.copyWith(color: OverlayColors.foreground),
      ),
      Padding(
        padding: const EdgeInsets.only(top: Space.s8),
        child: MetaLine(
          titleFacts(t, hero.details, rating: true),
          color: OverlayColors.foreground,
          style: type.bodySmall,
        ),
      ),
      if (plot.isEmpty)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Text(
              plot,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.bodySmall.copyWith(
                color: OverlayColors.foregroundSecondary,
              ),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: Space.s24),
        child: HeroActions(
          compact: false,
          children: [
            hero.playAction,
            if (t.canHaveEpisodes == true)
              SButton(
                label: 'Episodes',
                icon: Icons.video_library_outlined,
                onPressed: hero.onEpisodes,
              ),
            ...hero.actions,
            if (hero.details case final details?)
              SButton(
                label: 'About',
                icon: Icons.info_outline_rounded,
                onPressed: () => showAboutTitle(context, t, details),
              ),
          ],
        ),
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, part) in parts.indexed)
          Reveal(
            delay: Duration(milliseconds: 60 * i),
            child: part,
          ),
      ],
    );
  }
}
