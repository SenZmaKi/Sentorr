import 'package:flutter/material.dart';

import '../../../player/playback_controls.dart';
import '../../../player/session.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../shared/theme/theme.dart';

/// What stopped playback, in the few words a docked or popped-out player
/// has room for. Expanding it shows the full explanation and choices.
class MiniStatus extends StatelessWidget {
  const MiniStatus({super.key, required this.controls, required this.session});

  final PlaybackControls controls;
  final PlayerSession session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controls.status,
    builder: (context, stream, _) {
      final text = switch (stream) {
        _ when session.queue == null && session.error != null =>
          'Couldn’t find what to play',
        StreamStatus(compromising: true) => 'No exact match for this one',
        StreamStatus(stage: StreamStage.switching, retryAt: null) =>
          'This torrent couldn’t start',
        StreamStatus(stage: StreamStage.switching) => 'Trying another torrent',
        StreamStatus(stage: StreamStage.failed, localFile: _?) =>
          'Couldn’t play this file',
        StreamStatus(stage: StreamStage.failed) => 'Couldn’t play this',
        _ => null,
      };
      if (text == null) return const SizedBox.shrink();
      final type = context.type;
      return IgnorePointer(
        child: Semantics(
          liveRegion: true,
          container: true,
          child: ColoredBox(
            color: context.player.scrim,
            child: Padding(
              padding: const EdgeInsets.all(Space.s8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: Space.s4,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: IconSizes.control,
                      color: context.player.foreground,
                    ),
                    Text(
                      text,
                      style: type.label.copyWith(
                        color: context.player.foreground,
                      ),
                    ),
                    Text(
                      'Expand for options',
                      style: type.caption.copyWith(
                        color: context.player.foregroundSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
