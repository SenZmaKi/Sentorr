import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../lists/notifier.dart';
import '../../../titles/airing.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/title_poster.dart';
import '../../components/elsewhere_control.dart';
import '../../components/hover_preview.dart';
import '../../components/interactive.dart';
import '../../components/surface.dart';
import '../../components/text_link.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_icons.dart';
import 'person_format.dart';

/// One credit in a filmography: the year in a ledger column (blank when
/// it repeats the row above), a small poster, the title with its kind and
/// role, and the rating at the end. A row on the page plane: hover fills
/// it and a tap opens the title.
class FilmographyRow extends ConsumerWidget {
  const FilmographyRow({
    super.key,
    required this.credit,
    required this.onOpen,
    this.onEpisodes,
    this.showYear = true,
    this.compact = false,
  });

  final ImdbFilmCredit credit;
  final VoidCallback onOpen;

  /// Shows which episodes of a series they worked on.
  final VoidCallback? onEpisodes;

  /// False under another row of the same year, so years read as groups.
  final bool showYear;
  final bool compact;

  static const double _thumb = 40;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = credit.title;
    final role = roleLabel(credit);
    final episodes = credit.episodeCount;
    final status = ref.watch(watchStatusProvider(t.id));
    final upcoming = isUpcomingTitle(t);
    final kind = [
      kindLabel(t),
      if (upcoming) 'Not out yet',
      if (credit.episodeYears case (final from, final to?) when to != from)
        '$from–$to',
    ].join(' · ');
    final count = episodes == null
        ? null
        : '${credit.moreEpisodes ? 'At least ' : ''}$episodes '
              '${episodes == 1 ? 'episode' : 'episodes'}';
    final mono = context.type.technical;
    // The poster rests a pointer's preview; holding the row opens it too.
    return HoverPreview(
      width: 360,
      align: PreviewAlign.start,
      preview: (_) => PickUpPreview(
        title: t,
        onOpen: onOpen,
        onPlay: upcoming ? null : () => ref.playOrPickUp(t),
      ),
      child: Interactive(
        onTap: onOpen,
        borderRadius: Radii.control,
        excludeChildSemantics: false,
        semanticLabel: [
          describeTitle(t, role == null ? null : 'as $role'),
          ?status?.label,
        ].join(', '),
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
              HoverPreviewTrigger(
                child: DepthBox(
                  style: context.depth.of(SurfaceDepth.raised),
                  radius: Radii.chip,
                  width: _thumb,
                  height: _thumb * 3 / 2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.chip),
                    child: TitleArtwork(image: t.poster),
                  ),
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
                    Wrap(
                      spacing: Space.s12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        MetaLine([
                          // What the viewer has of it, ahead of what it is.
                          if (status != null)
                            MetaItem(status.label, icon: statusIcon(status)),
                          if (ref.watch(offlineStateProvider(t.id))
                              is Downloaded)
                            const MetaItem(
                              'Downloaded',
                              icon: Icons.download_done_rounded,
                            ),
                          ?elsewhereFact(ref, t.id),
                          MetaItem(kind),
                          if (onEpisodes == null && count != null)
                            MetaItem(count),
                        ]),
                        if (onEpisodes != null && count != null)
                          TextLink(
                            count,
                            semanticLabel: 'Show their $count of ${t.title}',
                            onTap: onEpisodes!,
                            style: context.type.caption.copyWith(
                              color: c.foreground,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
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
      ),
    );
  }
}
