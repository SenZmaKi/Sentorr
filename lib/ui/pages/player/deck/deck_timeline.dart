import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/playback_controls.dart';
import '../../../../settings/notifier.dart';
import '../../../components/interactive.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import '../scrubber.dart';
import '../seek_track.dart';
import '../skip_segments.dart';

/// The seek bar with the time at each end above it: where playback is, in
/// which part, and how long there is to go.
class DeckTimeline extends StatelessWidget {
  const DeckTimeline({super.key, required this.actions});

  final PlayerActions actions;

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(20.0);
    // A finger's band reaches well above the track; the times sit in it.
    final overlap = context.density.isTouch ? Space.s12 : 0.0;
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.only(top: line - overlap),
          child: Scrubber(
            actions: actions,
            ui: PlayerUiScope.of(context),
            // The time looked at stands clear of those at the ends.
            lift: line - overlap / 2,
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _Times(controls: actions.controls),
        ),
      ],
    );
  }
}

class _Times extends ConsumerWidget {
  const _Times({required this.controls});

  final PlaybackControls controls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remaining = ref.watch(
      settingsProvider.select((s) => s.streaming.showRemainingTime),
    );
    final player = context.player;
    final style = context.type.timecode.copyWith(color: player.foreground);
    final quiet = TextStyle(color: player.foregroundSecondary);
    void swap() => ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            streaming: s.streaming.copyWith(showRemainingTime: !remaining),
          ),
        )
        .ignore();
    return ListenableBuilder(
      listenable: Listenable.merge([
        controls.position,
        controls.duration,
        controls.speed,
      ]),
      builder: (context, _) {
        final position = controls.position.value;
        final duration = controls.duration.value;
        final speed = controls.speed.value;
        final end = Text(
          remaining
              ? '−${clockLabel(duration - position)}'
              : clockLabel(duration),
          maxLines: 1,
          style: style,
        );
        return Row(
          children: [
            Expanded(
              child: IgnorePointer(
                child: SkipSegments(
                  controls: controls,
                  builder: (context, found, _) {
                    final part = duration <= Duration.zero
                        ? null
                        : chapterAt(
                            Scrubber.chapters(found, duration),
                            position.inMilliseconds / duration.inMilliseconds,
                          );
                    return Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: clockLabel(position)),
                          if (part != null)
                            TextSpan(text: '  ${part.label}', style: quiet),
                          // Never forgotten when it is not the usual one.
                          if (speed != 1)
                            TextSpan(
                              text: '  ${rateLabel(speed)}',
                              style: quiet,
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    );
                  },
                ),
              ),
            ),
            if (context.input != InputMode.remote)
              Interactive(
                onTap: swap,
                semanticLabel: remaining ? 'Show the length' : 'Show time left',
                builder: (context, _) => Padding(
                  padding: const EdgeInsets.only(left: Space.s24),
                  child: end,
                ),
              )
            else
              end,
          ],
        );
      },
    );
  }
}
