import 'package:flutter/material.dart';

import '../../../player/stream/torrent_playback.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/progress_track.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import 'menu_rows.dart';
import 'player_layout.dart';

/// A torrent failed to start and the next one follows shortly: what went
/// wrong, which torrent is next, and the countdown, with the chance to
/// choose instead or skip the wait. Any choice ends the countdown. Also asks
/// about a torrent found for the queue that compromises on the viewer's
/// preferences, as starting from a title page would. With countdowns off in
/// settings, either waits for a choice.
class SwitchingPrompt extends StatefulWidget {
  const SwitchingPrompt({
    super.key,
    required this.status,
    required this.onChoose,
    required this.onNow,
  });

  /// In [StreamStage.switching].
  final StreamStatus status;
  final VoidCallback onChoose, onNow;

  @override
  State<SwitchingPrompt> createState() => _SwitchingPromptState();
}

class _SwitchingPromptState extends State<SwitchingPrompt>
    with SingleTickerProviderStateMixin {
  late final _countdown = AnimationController(
    vsync: this,
    duration: widget.status.retryDelay,
  );

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(SwitchingPrompt old) {
    super.didUpdateWidget(old);
    if (old.status.retryAt != widget.status.retryAt) _start();
  }

  /// Picks up wherever the playback's own timer stands.
  void _start() {
    final at = widget.status.retryAt;
    if (at == null) return _countdown.stop();
    _countdown.duration = widget.status.retryDelay;
    final total = widget.status.retryDelay.inMilliseconds;
    final left = at.difference(DateTime.now());
    _countdown.forward(
      from: total <= 0 ? 1 : (1 - left.inMilliseconds / total).clamp(0.0, 1.0),
    );
  }

  @override
  void dispose() {
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final type = context.type;
    final s = widget.status;
    final compromise = s.compromising;
    final pad = context.playerLayout.handheld ? Space.s16 : Space.s24;
    // Scrolls rather than overflows in a phone held sideways.
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(pad),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: PlayerMenuSurface(
            padding: EdgeInsets.all(pad),
            child: Semantics(
              liveRegion: true,
              container: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    spacing: Space.s8,
                    children: [
                      Icon(
                        compromise
                            ? Icons.info_outline_rounded
                            : Icons.error_outline_rounded,
                        size: IconSizes.control,
                        color: compromise ? c.warning : c.error,
                      ),
                      Expanded(
                        child: Text(
                          compromise
                              ? 'No exact match for this one'
                              : 'This torrent couldn’t start',
                          style: type.subtitle.copyWith(color: c.foreground),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.s8),
                  Text(
                    s.problem ?? '',
                    style: type.bodySmall.copyWith(
                      color: c.foregroundSecondary,
                    ),
                  ),
                  const SizedBox(height: Space.s16),
                  AnimatedBuilder(
                    animation: _countdown,
                    builder: (context, _) {
                      if (s.retryAt == null) {
                        return Text(
                          compromise ? 'Closest torrent' : 'Next torrent',
                          style: type.label.copyWith(color: c.foreground),
                        );
                      }
                      final seconds =
                          (s.retryDelay.inMilliseconds *
                                  (1 - _countdown.value) /
                                  1000)
                              .ceil();
                      return Text(
                        compromise
                            ? 'Playing the closest torrent in ${seconds}s'
                            : 'Trying the next torrent in ${seconds}s',
                        style: type.label.copyWith(color: c.foreground),
                      );
                    },
                  ),
                  const SizedBox(height: Space.s4),
                  Text(
                    s.next!.release.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.technical.copyWith(color: c.foregroundMuted),
                  ),
                  if (s.retryAt != null) ...[
                    const SizedBox(height: Space.s16),
                    ProgressTrack(progress: _countdown),
                  ],
                  const SizedBox(height: Space.s24),
                  DialogActions(
                    children: [
                      SButton(
                        label: 'Choose torrent',
                        icon: Icons.swap_horiz_rounded,
                        onPressed: widget.onChoose,
                      ),
                      InitialFocus(
                        child: SButton.primary(
                          label: compromise ? 'Play now' : 'Try now',
                          icon: Icons.play_arrow_rounded,
                          onPressed: widget.onNow,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
