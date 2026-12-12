import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/cards/title_poster.dart';
import '../../components/interactive.dart';
import '../../components/surface.dart';
import '../../components/title_artwork.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'person_format.dart';

/// One credit in a filmography: the year in a ledger column (blank when
/// it repeats the row above), a small poster, the title with its kind and
/// role, and the rating at the end. A row on the page plane: hover fills
/// it and a tap opens the title.
class FilmographyRow extends StatelessWidget {
  const FilmographyRow({
    super.key,
    required this.credit,
    required this.onOpen,
    this.showYear = true,
    this.compact = false,
  });

  final ImdbFilmCredit credit;
  final VoidCallback onOpen;

  /// False under another row of the same year, so years read as groups.
  final bool showYear;
  final bool compact;

  static const double _thumb = 40;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = credit.title;
    final role = roleLabel(credit);
    final episodes = credit.episodeCount;
    final kind = [
      kindLabel(t),
      if (episodes != null)
        '$episodes ${episodes == 1 ? 'episode' : 'episodes'}',
      if (credit.episodeYears case (final from, final to?) when to != from)
        '$from–$to',
    ].join(' · ');
    final mono = context.type.technical;
    return Interactive(
      onTap: onOpen,
      borderRadius: Radii.control,
      semanticLabel: describeTitle(t, role == null ? null : 'as $role'),
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        curve: Motion.change,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s8,
          vertical: Space.s8,
        ),
        decoration: BoxDecoration(
          color: s.pressed
              ? c.statePressed
              : s.hovered
              ? c.stateHover
              : c.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: Row(
          children: [
            SizedBox(
              width: compact ? 40 : 56,
              child: Text(
                showYear ? '${credit.year ?? 'TBA'}' : '',
                style: mono.copyWith(
                  color: c.foregroundSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            DepthBox(
              style: context.depth.of(SurfaceDepth.raised),
              radius: Radii.chip,
              width: _thumb,
              height: _thumb * 3 / 2,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.chip),
                child: TitleArtwork(image: t.poster),
              ),
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(
                      color: c.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (role != null)
                    Text(
                      role,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.bodySmall.copyWith(
                        color: c.foregroundSecondary,
                      ),
                    ),
                  Text(
                    kind,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.caption.copyWith(
                      color: c.foregroundMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.s12),
            if (t.rating case final r?)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: Space.s4,
                children: [
                  Icon(
                    Icons.star_rounded,
                    size: IconSizes.metadata,
                    color: c.foregroundMuted,
                  ),
                  Text(
                    r.toStringAsFixed(1),
                    style: mono.copyWith(color: c.foreground),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
