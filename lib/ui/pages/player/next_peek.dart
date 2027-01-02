import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../components/artwork_frame.dart';
import '../../components/motion.dart';
import '../../components/player_control.dart';
import '../../components/title_artwork.dart';
import '../../components/skeleton.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'bar_parts.dart';
import 'menu_rows.dart';

/// A queue navigation control sharing a floating media preview above the bar.
class QueueControl extends StatefulWidget {
  const QueueControl({
    super.key,
    required this.item,
    required this.onPressed,
    this.previous = false,
    this.restarts = false,
    this.loading = false,
    this.fill,
  });

  /// As [PlayerControl.fill].
  final Color? fill;

  /// Null when the next season is still to be fetched.
  final PlaybackItem? item;
  final bool previous;

  /// Previous goes to the start of [item], the current one, first.
  final bool restarts;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  State<QueueControl> createState() => _QueueControlState();
}

class _QueueControlState extends State<QueueControl> {
  final _link = LayerLink();
  final _portal = OverlayPortalController();

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final label = widget.restarts
        ? 'Restart'
        : widget.previous
        ? 'Previous'
        : 'Next';
    final shortcut = widget.previous ? 'Shift+P' : 'Shift+N';
    void peek(bool show) {
      if (!show) {
        _portal.hide();
      } else if (item != null || widget.loading) {
        _portal.show();
      }
    }

    return MouseRegion(
      onEnter: (_) => peek(true),
      onExit: (_) => peek(false),
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) => CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.bottomLeft,
            offset: const Offset(-Space.s8, -Space.s12),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: IgnorePointer(
                child: item == null
                    // The lookup may end without a next item meanwhile.
                    ? widget.loading
                          ? const _LoadingPeek()
                          : const SizedBox.shrink()
                    : _Peek(
                        item: item,
                        label: context.input == InputMode.remote
                            ? label
                            : '$label · $shortcut',
                      ),
              ),
            ),
          ),
          // A remote has no pointer to rest here; its focus does instead.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) =>
                peek(focused && context.input == InputMode.remote),
            child: PlayerControl(
              icon: widget.previous
                  ? Icons.skip_previous_rounded
                  : Icons.skip_next_rounded,
              tooltip: widget.loading
                  ? 'Loading next episode'
                  : item == null && !widget.previous
                  ? widget.onPressed == null
                        ? 'No next episode'
                        : 'Next season ($shortcut)'
                  : '$label ($shortcut)',
              // The preview already identifies the destination.
              showTooltip: item == null,
              detail: item == null ? null : itemLabel(item),
              onPressed: widget.loading ? null : widget.onPressed,
              fill: widget.fill,
              child: widget.loading
                  ? const SizedBox.square(
                      dimension: IconSizes.control,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _Peek extends StatelessWidget {
  const _Peek({required this.item, required this.label});

  final PlaybackItem item;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Reveal(
      offset: Space.s4,
      child: PlayerMenuSurface(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.control),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TitleArtwork(image: item.artwork),
                    if (item.isEpisode)
                      Positioned(
                        left: Space.s8,
                        top: Space.s8,
                        child: OverlayBadge(
                          episodeCode(item.season, item.episode),
                          technical: true,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.s4,
                Space.s8,
                Space.s4,
                Space.s4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: context.type.caption.copyWith(
                      color: context.colors.foregroundMuted,
                    ),
                  ),
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(
                      color: context.colors.foreground,
                      fontWeight: FontWeight.w600,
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

class _LoadingPeek extends StatelessWidget {
  const _LoadingPeek();
  @override
  Widget build(BuildContext context) => PlayerMenuSurface(
    width: 260,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AspectRatio(
          aspectRatio: 16 / 9,
          child: Skeleton(radius: Radii.control),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.s4,
            Space.s8,
            Space.s4,
            Space.s4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Skeleton.text(
                sample: 'Next · Shift+N',
                style: context.type.caption,
              ),
              Skeleton.text(
                sample: 'Next episode title',
                style: context.type.label,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
