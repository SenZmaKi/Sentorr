import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/app_image.dart';
import '../../components/artwork_frame.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../components/skeleton.dart';
import '../../components/title_artwork.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'person_format.dart';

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
              _PosterWall(titles: _wall(details)),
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
                      child: _Portrait(
                        image: details?.image ?? person.image,
                        rank: details?.meterRank,
                        width: portrait,
                      ),
                    ),
                    SizedBox(width: wide ? Space.s32 : Space.s24),
                  ],
                  Expanded(
                    child: _Copy(
                      hero: this,
                      wide: wide,
                      compact: layout.compact,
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

/// Posters behind the hero: what they are known for, then their most
/// voted other work, without repeats.
List<ImdbTitle> _wall(ImdbPersonDetails? d) {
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
class _PosterWall extends StatelessWidget {
  const _PosterWall({required this.titles});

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

class _Portrait extends StatelessWidget {
  const _Portrait({required this.image, required this.width, this.rank});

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

class _Copy extends StatelessWidget {
  const _Copy({required this.hero, required this.wide, required this.compact});

  final PersonHero hero;
  final bool wide;
  final bool compact;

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
    return [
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
      if (d?.nicknames case final names? when names.isNotEmpty)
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
            SButton.primary(
              label: 'Filmography',
              icon: Icons.view_list_rounded,
              onPressed: hero.onFilmography,
            ),
            SButton(
              label: 'Biography',
              icon: Icons.notes_rounded,
              onPressed: hero.onBiography,
            ),
            SButton(
              label: 'Open on IMDb',
              icon: Icons.open_in_new_rounded,
              onPressed: hero.onImdb,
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
