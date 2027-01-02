import 'package:flutter/material.dart';

import '../../../../player/models.dart';
import '../../../components/player_control.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../bar_parts.dart';
import '../next_peek.dart';
import '../player_actions.dart';
import '../remote_focus.dart';
import '../remote_scope.dart';

/// Previous, Play and Next. They keep their places whatever the queue holds,
/// so Play is always in the middle.
class DeckTransport extends StatelessWidget {
  const DeckTransport({
    super.key,
    required this.actions,
    required this.queue,
    required this.resolving,
  });

  final PlayerActions actions;
  final PlayQueue? queue;
  final bool resolving;

  static const _gap = Space.s16;

  /// At most; a finger's are smaller.
  static const width = PlayerMetrics.play + (PlayerMetrics.control + _gap) * 2;

  @override
  Widget build(BuildContext context) {
    final controls = actions.controls, queue = this.queue;
    final player = context.player, touch = context.input.isTouch;
    final next = queue?.next;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        ValueListenableBuilder(
          valueListenable: controls.position,
          builder: (context, _, _) {
            final restarts = controls.pastStart || queue?.previous == null;
            return QueueControl(
              item: restarts ? queue?.current : queue?.previous,
              previous: true,
              restarts: restarts,
              fill: player.controlGroup,
              onPressed: queue == null ? null : actions.previous,
            );
          },
        ),
        ValueListenableBuilder(
          valueListenable: controls.playing,
          builder: (context, playing, _) => RemoteAnchor(
            RemoteSpot.play,
            child: PlayerIconSize(
              size: touch
                  ? PlayerMetrics.iconPlayTouch
                  : PlayerMetrics.iconPlay,
              child: PlayerControl(
                icon: Icons.play_arrow_rounded,
                tooltip: playing ? 'Pause (k)' : 'Play (k)',
                size: touch ? PlayerMetrics.playTouch : PlayerMetrics.play,
                fill: player.foreground,
                ink: player.onForeground,
                onPressed: () => actions.togglePlay(acknowledge: false),
                child: PlayPauseGlyph(
                  playing: playing,
                  color: player.onForeground,
                ),
              ),
            ),
          ),
        ),
        QueueControl(
          item: next,
          loading: resolving && next == null,
          fill: player.controlGroup,
          onPressed: next != null || queue?.canExtend == true
              ? actions.next
              : null,
        ),
      ],
    );
  }
}
