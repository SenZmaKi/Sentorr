import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/artwork_frame.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import '../../shared/layout/adaptive.dart';
import 'person_format.dart';
import 'person_hero.dart';
import 'person_portrait.dart';

/// The hero's words and actions: who they are, life facts, awards and the
/// opening of their biography.
class PersonHeroCopy extends StatelessWidget {
  const PersonHeroCopy({
    super.key,
    required this.hero,
    required this.wide,
    required this.compact,
    required this.portrait,
  });

  final PersonHero hero;
  final bool wide;
  final bool compact;

  /// Carries a small headshot, where there is no room for one beside it.
  final bool portrait;

  List<MetaItem> _facts(ImdbPersonDetails d) => [
    if (lifeLabel(d) case final life?)
      MetaItem(life, icon: Icons.cake_outlined),
    if (d.birthPlace case final place?)
      MetaItem(place, icon: Icons.place_outlined),
    if (d.height case final height?)
      MetaItem(height, icon: Icons.height_rounded),
  ];

  List<Widget> _parts(BuildContext context, {required bool short}) {
    final type = context.type;
    final remote = context.input == InputMode.remote;
    final d = hero.details;
    final professions = d?.professions ?? const [];
    final prestige = prestigeLabel(d?.prestigiousAward);
    final awards = d == null ? null : awardsLabel(d);
    final facts = d == null ? const <MetaItem>[] : _facts(d);
    final bio = d?.bio
        ?.split('\n')
        .firstWhere((p) => p.trim().isNotEmpty, orElse: () => '')
        .trim();
    final secondary = OverlayColors.foregroundSecondary;
    // Like the title hero, parts that arrive with details hold their slot
    // so their arrival does not replay the reveal of the parts after them.
    final image = d?.image ?? hero.person.image;
    return [
      if (portrait && image != null)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.s12),
          child: PersonPortrait(image: image, width: short ? 64 : 88),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: Space.s12),
        child: OverlayBadge(
          professions.isEmpty
              ? (hero.loading ? 'Loading' : 'Person')
              : professions.take(3).join(' · '),
          icon: Icons.person_outline_rounded,
        ),
      ),
      Text(
        d?.name ?? hero.person.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style:
            (wide
                    ? type.display
                    : compact
                    ? type.headlineCompact
                    : type.headline)
                .copyWith(color: OverlayColors.foreground),
      ),
      if (d?.nicknames case final names? when names.isNotEmpty && !remote)
        Padding(
          padding: const EdgeInsets.only(top: Space.s4),
          child: Text(
            'Also known as ${names.join(', ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.bodySmall.copyWith(color: secondary),
          ),
        )
      else
        const SizedBox.shrink(),
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: MetaLine(
          hero.loading && facts.isEmpty
              ? const [
                  MetaItem(
                    'Born Jan 1, 1970 in a city',
                    icon: Icons.cake_outlined,
                    loading: true,
                  ),
                ]
              : facts,
          maxLines: 2,
          color: OverlayColors.foreground,
          style: type.bodySmall,
        ),
      ),
      if (prestige == null && awards == null)
        const SizedBox.shrink()
      else
        Padding(
          padding: const EdgeInsets.only(top: Space.s8),
          child: _Awards(prestige: prestige, awards: awards),
        ),
      // A short window keeps the actions in view: the biography waits in
      // its sheet.
      if (bio != null && bio.isNotEmpty && !short)
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: Text(
            bio,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: (wide ? type.bodyLarge : type.bodySmall).copyWith(
              color: secondary,
            ),
          ),
        )
      else if (hero.loading && !short)
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Space.s4,
            children: [
              for (final f in const [1.0, 0.92, 0.6])
                Skeleton.text(
                  widthFactor: f,
                  style: (wide ? type.bodyLarge : type.bodySmall).copyWith(
                    color: secondary,
                  ),
                ),
            ],
          ),
        )
      else
        const SizedBox.shrink(),
      if (d?.deathPlace case final place? when !short)
        Padding(
          padding: const EdgeInsets.only(top: Space.s12),
          child: _Detail(label: 'Died in', value: place),
        )
      else
        const SizedBox.shrink(),
      Padding(
        padding: const EdgeInsets.only(top: Space.s24),
        child: HeroActions(
          compact: compact,
          children: [
            InitialFocus(
              enabled: hero.onFilmography != null,
              child: SButton.primary(
                label: 'Filmography',
                icon: Icons.view_list_rounded,
                onPressed: hero.onFilmography,
              ),
            ),
            SButton(
              label: 'Biography',
              icon: Icons.notes_rounded,
              onPressed: hero.onBiography,
            ),
            // All there is to press while the rest loads.
            InitialFocus(
              enabled: hero.loading,
              child: SButton(
                label: 'Open on IMDb',
                icon: Icons.open_in_new_rounded,
                onPressed: hero.onImdb,
              ),
            ),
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
              // So does a television.
              short: context.screen.short || context.input == InputMode.remote,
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

/// "Won 1 Oscar of 7 nominations  ·  126 wins & 472 nominations": the
/// headline award readable, the overall tally muted.
class _Awards extends StatelessWidget {
  const _Awards({this.prestige, this.awards});

  final String? prestige;
  final String? awards;

  @override
  Widget build(BuildContext context) {
    final type = context.type.bodySmall;
    return Row(
      children: [
        const Icon(
          Icons.emoji_events_outlined,
          size: 16,
          color: OverlayColors.foreground,
        ),
        const SizedBox(width: Space.s4),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                if (prestige != null)
                  TextSpan(
                    text: prestige,
                    style: type.copyWith(
                      color: OverlayColors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                if (prestige != null && awards != null)
                  const TextSpan(text: '   '),
                if (awards != null)
                  TextSpan(
                    text: awards,
                    style: type.copyWith(color: OverlayColors.foregroundMuted),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// "Died in  Los Angeles": the label muted, the value readable, as the
/// title hero names key people.
class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final type = context.type.bodySmall;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label  ',
            style: type.copyWith(
              color: OverlayColors.foregroundMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
          TextSpan(
            text: value,
            style: type.copyWith(color: OverlayColors.foreground),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
