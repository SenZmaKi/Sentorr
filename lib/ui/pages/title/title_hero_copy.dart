import 'package:flutter/material.dart';

import '../../components/artwork_frame.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../components/text_link.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_icons.dart';
import 'about_title.dart';
import 'genre_link.dart';
import 'key_people.dart';
import 'title_hero.dart';

/// The hero's words and actions: kind, name, facts, genres, synopsis and
/// key people, then what can be done with the title.
class TitleHeroCopy extends StatelessWidget {
  const TitleHeroCopy({
    super.key,
    required this.hero,
    required this.wide,
    required this.compact,
    required this.poster,
  });

  final TitleHero hero;
  final bool wide;

  /// A phone: a smaller title and actions spanning the width.
  final bool compact;

  /// The poster beside the copy carries the rating.
  final bool poster;

  List<Widget> _parts(BuildContext context, {required bool short}) {
    final type = context.type;
    final t = hero.title;
    final original = hero.details?.originalTitle;
    final people = keyPeople(hero.details);
    final plot = t.plot ?? '';
    // Parts that arrive with details always hold a slot, so their arrival
    // does not shift (and replay) the reveal of the parts after them.
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: Space.s12),
        child: OverlayBadge(kindLabel(t), icon: kindIcon(t)),
      ),
      Text(
        t.title,
        maxLines: short ? 2 : 3,
        overflow: TextOverflow.ellipsis,
        style:
            (wide
                    ? type.display
                    : compact
                    ? type.headlineCompact
                    : type.headline)
                .copyWith(color: OverlayColors.foreground),
      ),
      if (original == null || original == t.title)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: Space.s4),
          child: Text(
            original,
            style: type.bodySmall.copyWith(
              color: OverlayColors.foregroundSecondary,
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: MetaLine(
          titleFacts(t, hero.details, rating: !poster),
          maxLines: 3,
          color: OverlayColors.foreground,
          style: type.bodySmall,
        ),
      ),
      // A short window keeps the actions in view: genres and credits
      // wait for the sections below.
      if (t.genres.isNotEmpty && !short)
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: Wrap(
            spacing: Space.s8,
            runSpacing: Space.s8,
            children: [for (final g in t.genres) GenreLink(g)],
          ),
        ),
      if (plot.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: Text(
            plot,
            maxLines: short ? 2 : 5,
            overflow: TextOverflow.ellipsis,
            style: (wide ? type.bodyLarge : type.bodySmall).copyWith(
              color: OverlayColors.foregroundSecondary,
            ),
          ),
        ),
      if (people.isEmpty || short)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.s4,
            children: [
              for (final (role, credits) in people.take(3))
                KeyPeople(role: role, credits: credits.take(3).toList()),
            ],
          ),
        ),
      if (hero.details == null)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: Space.s8),
          child: TextLink(
            'More about this title',
            style: type.bodySmall.copyWith(
              color: OverlayColors.foreground,
              fontWeight: FontWeight.w600,
            ),
            onTap: () => showAboutTitle(context, t, hero.details!),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: Space.s24),
        child: HeroActions(
          compact: compact,
          children: [
            hero.playAction,
            if (hero.title.canHaveEpisodes == true)
              SButton(
                label: 'Episodes',
                icon: Icons.video_library_outlined,
                onPressed: hero.onEpisodes,
              ),
            ...hero.actions,
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, part) in _parts(
              context,
              short: context.screen.short,
            ).indexed)
              Reveal(
                delay: Duration(milliseconds: 60 * i),
                child: part,
              ),
          ],
        ),
      ),
    );
  }
}
