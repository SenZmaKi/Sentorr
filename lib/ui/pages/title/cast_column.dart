import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/cast.dart';
import '../../../titles/paged.dart';
import '../../components/app_image.dart';
import '../../components/buttons.dart';
import '../../components/interactive.dart';
import '../../components/section_header.dart';
import '../../components/surface.dart';
import '../../components/title_artwork.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';

/// The cast as a vertical list, for the side column beside a series'
/// episodes on large layouts. The first few show; the rest on request.
class CastColumn extends ConsumerStatefulWidget {
  const CastColumn({super.key, required this.titleId, required this.cast});

  /// Width of the side column on the title page.
  static const double width = 320;

  final String titleId;
  final Paged<ImdbCredit> cast;

  @override
  ConsumerState<CastColumn> createState() => _CastColumnState();
}

class _CastColumnState extends ConsumerState<CastColumn>
    with AutomaticKeepAliveClientMixin {
  static const _shown = 10;
  bool _all = false;

  // Stays open while the page scrolls away.
  @override
  bool get wantKeepAlive => _all;

  void _expand(bool all) {
    setState(() => _all = all);
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final paged = widget.cast;
    final cast = paged.items;
    final shown = _all ? cast : cast.take(_shown).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          icon: Icons.people_alt_outlined,
          title: 'Cast',
          count: paged.countLabel,
        ),
        const SizedBox(height: Space.s16),
        for (final c in shown) _CastRow(c),
        Wrap(
          children: [
            if (_all && paged.hasMore)
              SButton.ghost(
                label: paged.error == null
                    ? 'Show more'
                    : "Couldn't load more. Try again",
                icon: paged.error == null
                    ? Icons.expand_more_rounded
                    : Icons.refresh,
                loading: paged.loadingMore,
                onPressed: ref
                    .read(castProvider(widget.titleId).notifier)
                    .loadMore,
              ),
            if (cast.length > _shown)
              SButton.ghost(
                label: _all
                    ? 'Show fewer'
                    : paged.hasMore
                    ? 'Show more'
                    : 'Show all',
                icon: _all
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                onPressed: () => _expand(!_all),
              ),
          ],
        ),
      ],
    );
  }
}

/// Headshot beside the name and character; opens their page. A row on
/// the page plane: hover fills it.
class _CastRow extends ConsumerWidget {
  const _CastRow(this.credit);

  static const _avatar = 48.0;

  final ImdbCredit credit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final role = credit.characters.isEmpty
        ? null
        : credit.characters.join(' / ');
    return Interactive(
      onTap: () => ref.openPerson(credit.person, categoryId: credit.categoryId),
      semanticLabel: [credit.person.name, ?role].join(', '),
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
            DepthBox(
              style: context.depth.of(SurfaceDepth.raised),
              radius: Radii.full,
              width: _avatar,
              height: _avatar,
              child: ClipOval(
                child: credit.person.image == null
                    ? const ArtworkPlaceholder(
                        icon: Icons.person_outline_rounded,
                      )
                    : TitleArtwork(
                        image: credit.person.image,
                        alignment: const Alignment(0, -0.6),
                      ),
              ),
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    credit.person.name,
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
                      style: context.type.caption.copyWith(
                        color: c.foregroundMuted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
