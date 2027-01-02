import 'dart:math' as math;

import 'captions_control.dart';

import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../components/motion.dart';
import '../../components/buttons.dart';
import '../../components/skeleton.dart';
import '../../components/player_control.dart';
import '../../shared/picture_in_picture.dart';
import '../../shared/screen_rotation.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'bar_fit.dart';
import 'bar_more.dart';
import 'bar_parts.dart';
import 'next_peek.dart';
import 'player_layout.dart';
import 'remote_scope.dart';
import 'remote_focus.dart';
import 'scrubber.dart';
import 'volume_control.dart';

/// Scrubber over one row of controls: transport and volume lead, where the
/// eye starts; captions, settings, queue and fullscreen trail. Controls the
/// row has no room for move, by priority, into a More menu ([fitBar]).
class BottomBar extends StatelessWidget {
  const BottomBar({
    super.key,
    required this.actions,
    required this.queue,
    this.resolving = false,
  });

  final PlayerActions actions;
  final PlayQueue? queue;
  final bool resolving;

  @override
  Widget build(BuildContext context) {
    final ui = PlayerUiScope.of(context);
    final layout = context.playerLayout;
    // A floating bar already insets its content.
    final edges = context.player.floatingBars
        ? EdgeInsets.zero
        : context.overscan;
    return MouseRegion(
      onEnter: (_) => ui.hovering = true,
      onExit: (_) => ui.hovering = false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(layout.barInset, edges.left),
          0,
          math.max(layout.barInset, edges.right),
          math.max(Space.s8, edges.bottom),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s8),
              child: Scrubber(actions: actions, ui: ui),
            ),
            SizedBox(
              height: PlayerMetrics.control,
              // Sized by the player, not the window: it shrinks while
              // docking, when the row must give way rather than overflow.
              child: LayoutBuilder(
                builder: (context, box) => ValueListenableBuilder(
                  valueListenable: actions.controls.speed,
                  builder: (context, rate, _) => ValueListenableBuilder(
                    valueListenable: actions.controls.duration,
                    builder: (context, duration, _) => _clipped(
                      context,
                      _row(context, ui, layout, box.maxWidth, rate, duration),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cuts off what a bar too narrow for it lays out past its ends, as while
  /// docking. A focused control draws a ring outside the row, which stays.
  Widget _clipped(BuildContext context, Widget row) {
    final remote = PlayerRemoteScope.maybeOf(context);
    if (remote == null) return ClipRect(child: row);
    return ClipRect(
      clipper: _Outside(context.focusStyle.reach),
      child: Focus(
        focusNode: remote.focus.buttons,
        includeSemantics: false,
        child: row,
      ),
    );
  }

  Widget _row(
    BuildContext context,
    PlayerUi ui,
    PlayerLayout layout,
    double width,
    double rate,
    Duration duration,
  ) {
    final queue = this.queue;
    final next = queue?.next;
    final controls = actions.controls, local = actions.local;
    final badge = rate == 1 ? null : rateLabel(rate);
    // What focus draws around the chip stays off the clock before it.
    final chipGap = layout.remote ? Space.s12 : 0.0;
    final around =
        PlayerMetrics.control +
        Space.s8 +
        chipGap +
        (badge == null ? 0 : _badgeWidth(context, badge));
    // Large text on a phone: the clock shrinks before it takes the room of
    // Play, one more control and what opens the rest.
    final clockWidth = math.min(
      _clockWidth(context, duration),
      math.max(0.0, width - around - PlayerMetrics.control * 2),
    );
    final fixed = around + clockWidth;
    final fit = fitBar(
      width: width,
      fixed: fixed,
      available: {
        if (local != null && ScreenRotation.supported(context))
          BarControl.rotate,
        // A television has one screen, always filled, and its own volume.
        if (local != null && !layout.remote) BarControl.fullscreen,
        BarControl.settings,
        BarControl.captions,
        if (!layout.remote) BarControl.reviews,
        if (local != null) BarControl.torrents,
        if (queue != null || resolving) BarControl.episodes,
        if (queue != null || resolving) BarControl.next,
        if (queue?.previous != null) BarControl.previous,
        if (local != null &&
            PictureInPicture.instance.supported &&
            !layout.remote)
          BarControl.popOut,
        if (layout.showVolume) BarControl.volume,
      },
    );
    bool has(BarControl c) => fit.shown.contains(c);
    final canOpenQueue = queue != null || resolving;
    return Row(
      children: [
        ValueListenableBuilder(
          valueListenable: controls.playing,
          builder: (context, playing, _) => RemoteAnchor(
            RemoteSpot.play,
            child: PlayerControl(
              icon: Icons.play_arrow_rounded,
              tooltip: playing ? 'Pause (k)' : 'Play (k)',
              onPressed: () => actions.togglePlay(acknowledge: false),
              child: PlayPauseGlyph(playing: playing),
            ),
          ),
        ),
        if (has(BarControl.previous))
          ValueListenableBuilder(
            valueListenable: controls.position,
            builder: (context, _, _) => QueueControl(
              item: controls.pastStart ? queue!.current : queue!.previous,
              previous: true,
              restarts: controls.pastStart,
              onPressed: actions.previous,
            ),
          ),
        if (has(BarControl.next))
          QueueControl(
            item: next,
            loading: resolving && next == null,
            onPressed: next != null || queue?.canExtend == true
                ? actions.next
                : null,
          ),
        if (has(BarControl.volume))
          ValueListenableBuilder(
            valueListenable: controls.volume,
            builder: (context, volume, _) => VolumeControl(
              volume: volume,
              actions: actions,
              spare: fit.spare,
              clockWidth: _clockWidth(context, duration),
              clock: Clock(controls: controls),
            ),
          )
        else ...[
          const SizedBox(width: Space.s8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: clockWidth),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Clock(controls: controls),
            ),
          ),
        ],
        Expanded(
          child: has(BarControl.episodes)
              ? Container(
                  alignment: Alignment.centerLeft,
                  padding: EdgeInsets.only(left: chipGap),
                  child: RemoteAnchor(
                    RemoteSpot.episodes,
                    child: queue == null
                        ? SButton.ghost(
                            label: 'Loading episodes',
                            labelContent: const ButtonLabelSkeleton(
                              sample: 'Episodes',
                            ),
                            icon: Icons.video_library_outlined,
                            onPressed: () => ui.toggle(PlayerPanel.queue),
                          )
                        : EpisodeChip(
                            item: queue.current,
                            open: ui.panel == PlayerPanel.queue,
                            onTap: canOpenQueue
                                ? () => ui.toggle(PlayerPanel.queue)
                                : null,
                          ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (has(BarControl.episodes)) const SizedBox(width: Space.s16),
        if (badge != null)
          Padding(
            padding: const EdgeInsets.only(right: Space.s8),
            child: RateBadge(
              label: badge,
              onTap: () => ui.toggle(PlayerPanel.settings),
            ),
          ),
        if (has(BarControl.captions)) CaptionsControl(actions: actions),
        if (has(BarControl.reviews))
          PlayerControl(
            icon: Icons.rate_review_outlined,
            tooltip: 'Reviews (e)',
            selected: ui.panel == PlayerPanel.reviews,
            onPressed: () => ui.toggle(PlayerPanel.reviews),
          ),
        if (has(BarControl.torrents))
          RemoteAnchor(
            RemoteSpot.torrents,
            child: PlayerControl(
              icon: Icons.swap_horiz_rounded,
              tooltip: 'Torrents (t)',
              selected: ui.panel == PlayerPanel.torrents,
              onPressed: local?.toggleTorrents,
            ),
          ),
        if (has(BarControl.settings))
          RemoteAnchor(
            RemoteSpot.settings,
            child: PlayerControl(
              icon: Icons.settings_outlined,
              tooltip: 'Settings (s)',
              selected: ui.panel == PlayerPanel.settings,
              onPressed: () => ui.toggle(PlayerPanel.settings),
              child: AnimatedRotation(
                turns: ui.panel == PlayerPanel.settings ? 0.125 : 0,
                duration: reduceMotion(context) ? Duration.zero : Motion.panel,
                curve: Motion.change,
                child: const Icon(Icons.settings_outlined),
              ),
            ),
          ),
        if (has(BarControl.popOut))
          PlayerControl(
            icon: Icons.picture_in_picture_alt_rounded,
            tooltip: 'Pop out (o)',
            onPressed: actions.popOut,
          ),
        if (fit.overflow.isNotEmpty)
          BarMore(
            controls: [
              for (final c in fit.overflow)
                if (c != BarControl.episodes || canOpenQueue) c,
            ],
            ui: ui,
            actions: actions,
            queue: queue,
            resolving: resolving,
          ),
        if (has(BarControl.rotate))
          PlayerControl(
            icon: Icons.screen_rotation_rounded,
            tooltip: 'Rotate',
            onPressed: () => actions.rotate(MediaQuery.orientationOf(context)),
          ),
        if (has(BarControl.fullscreen))
          PlayerControl(
            icon: ui.fullscreen
                ? Icons.fullscreen_exit_rounded
                : Icons.fullscreen_rounded,
            tooltip: ui.fullscreen ? 'Exit full screen (f)' : 'Full screen (f)',
            onPressed: actions.toggleFullscreen,
          ),
      ],
    );
  }

  /// The clock at its widest for [duration], at the current text scale.
  static double _clockWidth(BuildContext context, Duration duration) {
    final sample = clockLabel(duration).replaceAll(RegExp(r'\d'), '0');
    return _measure(context, '−$sample / $sample', context.type.timecode);
  }

  static double _badgeWidth(BuildContext context, String label) =>
      _measure(context, label, context.type.technical) + Space.s16 + Space.s8;

  static double _measure(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }
}

class _Outside extends CustomClipper<Rect> {
  const _Outside(this.reach);

  final double reach;

  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(reach);

  @override
  bool shouldReclip(_Outside old) => old.reach != reach;
}

/// "S1 E4 · Name" for episodes, the title for movies.
String itemLabel(PlaybackItem item) => item.isEpisode
    ? '${episodeCode(item.season, item.episode)} · ${item.name}'
    : item.name;
