import 'package:flutter/material.dart';

import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../artwork_frame.dart';
import '../buttons.dart';
import '../inline_link.dart';
import '../interactive.dart';
import '../remote/remote.dart';
import '../surface.dart';
import 'card_parts.dart';

/// The floating card a [HoverPreview] shows: landscape artwork fading into
/// the card, then title, facts, actions and synopsis. Tapping anywhere
/// outside the actions opens [onOpen]. With a TV remote it starts on the
/// first action, and Up from there reaches the card itself.
class PreviewCard extends StatelessWidget {
  const PreviewCard({
    super.key,
    required this.title,
    required this.artwork,
    required this.facts,
    required this.onOpen,
    this.eyebrow,
    this.onEyebrow,
    this.badge,
    this.stamp,
    this.rating,
    this.genres = const [],
    this.synopsis,
    this.primaryLabel = 'Play',
    this.primaryAction,
    this.primaryIcon = Icons.play_arrow_rounded,
    this.onPrimary,
    this.extraActions = const [],
  });

  final String title;
  final Widget artwork;
  final List<MetaItem> facts;

  /// Null for a card that only informs, e.g. an episode still to air.
  final VoidCallback? onOpen;

  /// Names a parent, e.g. an episode's series.
  final String? eyebrow;

  /// Opens what [eyebrow] names; without it the name is plain text.
  final VoidCallback? onEyebrow;

  /// Top-left stamp on the artwork, e.g. an episode code.
  final String? badge;

  /// Drawn where [badge] would be when there is none, e.g. a list status.
  final Widget? stamp;

  /// Shown as a star chip on the artwork.
  final String? rating;
  final List<String> genres;
  final String? synopsis;
  final String primaryLabel;
  final Widget? primaryAction;
  final IconData primaryIcon;
  final VoidCallback? onPrimary;

  /// Actions after the primary one, e.g. a download button.
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final type = context.type;
    final floating = context.depth.of(SurfaceDepth.floating);
    final card = DepthBox(
      style: floating,
      radius: Radii.card,
      border: Border.all(color: c.borderStrong),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card - 1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              // A short window gives its height to the actions.
              aspectRatio: context.screen.short ? 3 : 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  artwork,
                  // Melts the artwork into the card instead of a hard edge.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [floating.fill.clear, floating.fill],
                        stops: const [0.6, 1],
                      ),
                    ),
                  ),
                  if (badge != null)
                    Positioned(
                      left: Space.s12,
                      top: Space.s12,
                      child: OverlayBadge(badge!, technical: true),
                    )
                  else if (stamp != null)
                    Positioned(left: Space.s12, top: Space.s12, child: stamp!),
                  if (rating != null)
                    Positioned(
                      right: Space.s12,
                      top: Space.s12,
                      child: OverlayBadge(
                        rating!,
                        icon: Icons.star_rounded,
                        technical: true,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.s16,
                0,
                Space.s16,
                Space.s16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (eyebrow != null) ...[
                    if (onEyebrow case final open?)
                      InlineLink(
                        onTap: open,
                        semanticLabel: 'More info about $eyebrow',
                        child: CardEyebrow(eyebrow!),
                      )
                    else
                      CardEyebrow(eyebrow!),
                    const SizedBox(height: Space.s2),
                  ],
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.subtitle.copyWith(color: c.foreground),
                  ),
                  const SizedBox(height: Space.s4),
                  MetaLine(facts),
                  const SizedBox(height: Space.s12),
                  // A press on a control that is off, or just beside one,
                  // is not a press on the card.
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                    excludeFromSemantics: true,
                    child: InitialFocus(
                      child: Wrap(
                        spacing: Space.s8,
                        runSpacing: Space.s8,
                        children: [
                          primaryAction ??
                              SButton.primary(
                                label: primaryLabel,
                                icon: primaryIcon,
                                onPressed: onPrimary,
                              ),
                          ...extraActions,
                        ],
                      ),
                    ),
                  ),
                  if (genres.isNotEmpty) ...[
                    const SizedBox(height: Space.s12),
                    Text(
                      genres.join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(
                        color: c.foregroundSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (synopsis case final text? when text.isNotEmpty) ...[
                    const SizedBox(height: Space.s8),
                    Text(
                      text,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodySmall.copyWith(color: c.foregroundMuted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (onOpen == null) return card;
    return Interactive(
      onTap: onOpen,
      button: false,
      borderRadius: Radii.card,
      excludeChildSemantics: false,
      builder: (_, _) => card,
    );
  }
}
