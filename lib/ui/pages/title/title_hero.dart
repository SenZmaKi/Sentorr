import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/artwork_frame.dart';
import '../../components/hero_frame.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../components/title_artwork.dart';
import '../../shared/theme/theme.dart';
import '../../shared/layout/adaptive.dart';
import 'title_hero_copy.dart';
import 'title_hero_tv.dart';

/// The title's backdrop carrying everything a viewer decides on: Back, the
/// poster with its rating, name, facts, genres, synopsis, key people and
/// actions. Renders from the catalog summary at once; [details] fill in
/// the certificate, counts, people and backdrop as they arrive.
///
/// On a television it is kept short, so the next section shows: no poster,
/// and genres, people and the whole synopsis wait behind About. The remote's
/// Back stands in for the button.
class TitleHero extends StatelessWidget {
  const TitleHero({
    super.key,
    required this.title,
    required this.onBack,
    this.details,
    required this.playAction,
    this.onEpisodes,
    this.actions = const [],
  });

  final ImdbTitle title;
  final ImdbTitleDetails? details;
  final VoidCallback onBack;

  /// Play, Resume or when it comes out.
  final Widget playAction;

  /// Series only: jumps to the episode list; null keeps the button disabled.
  final VoidCallback? onEpisodes;

  /// Further actions after Play and Episodes, e.g. Download or Follow.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final layout = LayoutSize(box.biggest);
        final remote = context.input == InputMode.remote;
        final wide = layout.expanded && !remote;
        final pad = remote
            ? Space.s24
            : layout.pick(
                compact: Space.s16,
                medium: Space.s24,
                expanded: Space.s48,
              );
        // Two columns from medium: the poster (carrying the rating) beside
        // the copy. Short windows give the height to the copy instead.
        final posterWidth = context.screen.short || remote
            ? null
            : layout.pick<double?>(compact: null, medium: 160, expanded: 200);
        return HeroFrame(
          background: Stack(
            fit: StackFit.expand,
            children: [
              TitleBackdrop(title: title, waitForBackdrop: true),
              const ArtworkFade(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.15, 1],
              ),
              if (wide || remote)
                const ArtworkFade(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  stops: [0.3, 1],
                ),
            ],
          ),
          leading: remote
              ? null
              : ImageOverlayContext(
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
                HeroFrame.topPad(context, box.maxWidth, leading: !remote),
                pad,
                pad,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (posterWidth != null) ...[
                    Reveal(child: _Poster(title, width: posterWidth)),
                    SizedBox(width: wide ? Space.s32 : Space.s24),
                  ],
                  Expanded(
                    child: remote
                        ? InitialFocus(child: TitleHeroTv(hero: this))
                        : TitleHeroCopy(
                            hero: this,
                            wide: wide,
                            compact: layout.compact,
                            poster: posterWidth != null,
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

class _Poster extends StatelessWidget {
  const _Poster(this.title, {required this.width});

  final ImdbTitle title;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = title;
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: ArtworkFrame(
          active: false,
          artwork: TitleArtwork(image: t.poster),
          decorations: [
            if (t.rating != null)
              Positioned(
                right: Space.s8,
                top: Space.s8,
                child: Semantics(
                  label: 'Rated ${t.rating!.toStringAsFixed(1)} out of 10',
                  excludeSemantics: true,
                  child: OverlayBadge(
                    t.rating!.toStringAsFixed(1),
                    icon: Icons.star_rounded,
                    technical: true,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
