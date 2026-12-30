import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../components/artwork_frame.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/hero_frame.dart';
import '../../components/interactive.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// Spotlight backdrop with title, synopsis and the primary actions. Text sits
/// over bottom and leading artwork fades rather than trusting the image.
class FeaturedHero extends StatefulWidget {
  const FeaturedHero({
    super.key,
    required this.title,
    required this.facts,
    required this.synopsis,
    required this.artwork,
    this.genres = const [],
    this.badge,
    this.badgeIcon,
    this.pager,
    this.onPlay,
    this.playLabel = 'Play',
    this.playAction,
    this.onDetails,
  });

  final String title;

  /// Icon-led facts under the title: rating, kind, year, length.
  final List<MetaItem> facts;
  final List<String> genres;
  final String synopsis;
  final Widget artwork;
  final String? badge;
  final IconData? badgeIcon;

  /// Optional control to switch between featured titles.
  final Widget? pager;
  final VoidCallback? onPlay;

  /// e.g. "Resume" or "Continue S1 E4" for a title already started.
  final String playLabel;
  final Widget? playAction;
  final VoidCallback? onDetails;

  @override
  State<FeaturedHero> createState() => _FeaturedHeroState();
}

class _FeaturedHeroState extends State<FeaturedHero> {
  bool _cardFocused = false;
  bool _cardPressed = false;
  Timer? _pressTimer;

  @override
  void dispose() {
    _pressTimer?.cancel();
    super.dispose();
  }

  void _activateDetails() {
    if (widget.onDetails == null) return;
    _pressTimer?.cancel();
    setState(() => _cardPressed = true);
    _pressTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) setState(() => _cardPressed = false);
    });
    widget.onDetails?.call();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final layout = LayoutSize(box.biggest);
        final wide = layout.expanded;
        final short = context.screen.short;
        final compact = layout.compact;
        final pad = layout.pick(
          compact: Space.s16,
          medium: Space.s24,
          expanded: Space.s48,
        );
        // On a phone the pager takes its own row under the actions rather
        // than squeezing the copy beside it.
        final pagerBelow = compact;
        final banner = HeroFrame.stacked(context, box.maxWidth);
        final copy = AnimatedSwitcher(
          duration: Motion.reveal,
          switchInCurve: Motion.enter,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.bottomLeft,
            children: [...previous, ?current],
          ),
          // Keyed by title so each change replays the reveal.
          child: _Copy(
            key: ValueKey(widget.title),
            hero: widget,
            wide: wide,
            compact: compact,
            short: short,
            banner: banner,
          ),
        );
        final remote = context.input == InputMode.remote;
        Widget buildHero() => HeroFrame(
          banner: banner,
          background: Stack(
            fit: StackFit.expand,
            children: [
              widget.artwork,
              const ArtworkFade(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.25, 1],
              ),
              if (wide)
                const ArtworkFade(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  stops: [0.35, 1],
                ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              pad,
              banner
                  ? pad
                  : HeroFrame.topPad(context, box.maxWidth, leading: false),
              pad,
              pad,
            ),
            child: ImageOverlayContext(
              child: pagerBelow
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        copy,
                        if (widget.pager != null) ...[
                          const SizedBox(height: Space.s16),
                          Center(child: widget.pager),
                        ],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(child: copy),
                        if (widget.pager != null) ...[
                          const SizedBox(width: Space.s16),
                          widget.pager!,
                        ],
                      ],
                    ),
            ),
          ),
        );
        if (!remote) {
          return Interactive(
            onTap: widget.onDetails,
            semanticLabel: 'Details for ${widget.title}',
            excludeChildSemantics: false,
            borderRadius: Radii.panel,
            builder: (context, _) => buildHero(),
          );
        }
        // On TV remotes, keep the card's focus region above the bottom action
        // row so D-pad Up/Down moves freely between selecting the whole card
        // (scrolling the very top into view and opening Details) and pressing
        // Play/Resume directly.
        return CustomPaint(
          foregroundPainter: FocusHighlightPainter(
            visible: _cardFocused,
            pressed: _cardPressed,
            color: context.colors.focus,
            radius: Radii.panel,
          ),
          child: Stack(
            children: [
              buildHero(),
              if (widget.onDetails != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  bottom: pad + ControlHeights.touch + Space.s16,
                  child: Semantics(
                    button: true,
                    label: 'Details for ${widget.title}',
                    child: FocusableActionDetector(
                      onFocusChange: (focused) {
                        setState(() => _cardFocused = focused);
                        if (focused) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              Scrollable.ensureVisible(
                                context,
                                alignment: 0.0,
                                duration: const Duration(milliseconds: 180),
                              );
                            }
                          });
                        }
                      },
                      shortcuts: const {
                        SingleActivator(LogicalKeyboardKey.enter):
                            ActivateIntent(),
                        SingleActivator(LogicalKeyboardKey.space):
                            ActivateIntent(),
                        SingleActivator(LogicalKeyboardKey.select):
                            ActivateIntent(),
                        SingleActivator(LogicalKeyboardKey.gameButtonA):
                            ActivateIntent(),
                      },
                      actions: {
                        ActivateIntent: CallbackAction<ActivateIntent>(
                          onInvoke: (_) {
                            _activateDetails();
                            return null;
                          },
                        ),
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: widget.onDetails,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Copy extends StatelessWidget {
  const _Copy({
    super.key,
    required this.hero,
    required this.wide,
    required this.compact,
    required this.short,
    this.banner = false,
  });

  final FeaturedHero hero;
  final bool wide;

  /// A phone: a smaller title and actions spanning the width.
  final bool compact;

  /// A short window keeps to title, facts, two lines and the actions.
  final bool short;

  /// A phone banner: badge, title and actions only.
  final bool banner;

  List<Widget> _parts(SentorrType type) => [
    if (hero.badge != null)
      Padding(
        padding: const EdgeInsets.only(bottom: Space.s12),
        child: OverlayBadge(hero.badge!, icon: hero.badgeIcon),
      ),
    Text(
      hero.title,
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
    if (!banner)
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: MetaLine(
          hero.facts,
          color: OverlayColors.foreground,
          style: type.bodySmall,
        ),
      ),
    if (hero.genres.isNotEmpty && !short && !banner)
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: Wrap(
          spacing: Space.s8,
          runSpacing: Space.s8,
          children: [for (final g in hero.genres) OverlayGenreChip(g)],
        ),
      ),
    if (hero.synopsis.isNotEmpty && !banner)
      Padding(
        padding: const EdgeInsets.only(top: Space.s12),
        child: Text(
          hero.synopsis,
          maxLines: short ? 2 : 3,
          overflow: TextOverflow.ellipsis,
          // Supporting prose: a step down from the facts, so title and
          // facts lead.
          style: (wide ? type.body : type.bodySmall).copyWith(
            color: OverlayColors.foregroundMuted,
          ),
        ),
      ),
    Padding(
      padding: EdgeInsets.only(top: banner ? Space.s16 : Space.s24),
      child: HeroActions(
        compact: compact,
        inline: banner,
        children: [
          hero.playAction ??
              SButton.primary(
                label: hero.playLabel,
                icon: Icons.play_arrow_rounded,
                onPressed: hero.onPlay,
              ),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    return Align(
      alignment: Alignment.bottomLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, part) in _parts(type).indexed)
              Reveal(
                delay: Duration(milliseconds: 70 * i),
                child: part,
              ),
          ],
        ),
      ),
    );
  }
}
