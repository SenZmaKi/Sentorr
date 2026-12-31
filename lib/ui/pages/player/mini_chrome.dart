import 'dart:async';

import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../../player/playback_controls.dart';
import '../../components/motion.dart';
import '../../components/player_control.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/pop_out_window.dart';
import '../../shared/theme/theme.dart';
import 'bottom_bar.dart';
import 'elsewhere_stage.dart';
import 'player_actions.dart';
import 'seek_track.dart';

/// Controls for the docked and popped-out player: a progress line always,
/// and on hover a veil with expand and close, transport in the middle and
/// what is playing; a phone's small card shrinks them. Popped out, the
/// whole picture drags the window. Touch has no hover: a tap reveals the
/// veil (hiding after [PlayerMetrics.idle], counted from the last press)
/// and a tap on the veil hides it; Expand brings the player back. A remote
/// moves focus onto the controls, which holds the veil open.
class MiniChrome extends StatefulWidget {
  const MiniChrome({
    super.key,
    required this.actions,
    required this.item,
    required this.hasNext,
    required this.poppedOut,
    this.resolvingNext = false,
  });

  final PlayerActions actions;
  final PlaybackItem? item;
  final bool hasNext;
  final bool resolvingNext;
  final bool poppedOut;

  @override
  State<MiniChrome> createState() => _MiniChromeState();
}

class _MiniChromeState extends State<MiniChrome> {
  bool _shown = false;
  Timer? _idle;

  void _show(bool v) {
    if (v != _shown) setState(() => _shown = v);
  }

  void _toggleTouch() {
    _idle?.cancel();
    _show(!_shown);
    if (_shown) _idle = Timer(PlayerMetrics.idle, () => _show(false));
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  /// Touch: any press on the veil counts as activity, so it does not
  /// hide under the finger between controls.
  void _touched() {
    if (!_shown || !context.input.isTouch) return;
    _idle?.cancel();
    _idle = Timer(PlayerMetrics.idle, () => _show(false));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final duration = reduceMotion(context) ? Duration.zero : Motion.hover;
    return Focus(
      // The controls take focus, not the card around them.
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (context.input == InputMode.remote) _show(focused);
      },
      child: MouseRegion(
        onEnter: (_) => _show(true),
        onHover: (_) => _show(true),
        onExit: (_) => _show(false),
        child: Listener(
          onPointerDown: (_) => _touched(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Popped out, clicks pause like the full player; docked, they
            // bring the player back.
            onTap: widget.poppedOut
                ? a.togglePlay
                : context.input.isTouch
                ? _toggleTouch
                : a.expand,
            onPanStart: widget.poppedOut && PopOutWindow.instance.supported
                ? (_) => PopOutWindow.instance.startDragging()
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedOpacity(
                  opacity: _shown ? 1 : 0,
                  duration: duration,
                  child: IgnorePointer(
                    ignoring: !_shown,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: context.player.scrim),
                      child: LayoutBuilder(
                        builder: (context, box) => _veil(context, box.biggest),
                      ),
                    ),
                  ),
                ),
                if (a.linked case final linked?)
                  Positioned(
                    left: Space.s8,
                    right: Space.s8,
                    bottom: Space.s8,
                    // The veil has this corner for what is playing.
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _shown ? 0 : 1,
                        duration: duration,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: ValueListenableBuilder(
                            valueListenable: linked.device,
                            builder: (context, device, _) =>
                                ElsewhereLabel(device),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3,
                  child: _ProgressLine(controls: a.controls),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Corners above transport above the label, stacked so no target sits
  /// on another. A phone's card is small: its controls shrink and the
  /// label goes; too narrow for three, only play keeps the middle.
  Widget _veil(BuildContext context, Size size) {
    final a = widget.actions;
    final item = widget.item;
    final small = size.height < _roomy;
    final control = small ? _smallControl : PlayerMetrics.control;
    final skip = size.width >= control * 3 + Space.s8 * 2;
    // A Stack, not Flex rows: while the card animates to or from full
    // screen it passes through sizes no row of controls fits.
    return Padding(
      // Room for the ring of a remote's focus in the corners.
      padding: EdgeInsets.all(
        context.focusStyle.lifts ? context.focusStyle.reach : Space.s4,
      ),
      child: ClipRect(
        clipBehavior: context.focusStyle.lifts ? Clip.none : Clip.hardEdge,
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: PlayerControl(
                size: control,
                icon: widget.poppedOut
                    ? Icons.picture_in_picture_alt_rounded
                    : Icons.open_in_full_rounded,
                tooltip: widget.poppedOut ? 'Back to app' : 'Expand player',
                onPressed: a.expand,
              ),
            ),
            Align(
              alignment: Alignment.topRight,
              child: PlayerControl(
                size: control,
                icon: Icons.close_rounded,
                tooltip: a.linked == null ? 'Stop and close' : 'Hide',
                onPressed: a.linked?.dismiss ?? a.close,
              ),
            ),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (skip)
                    PlayerControl(
                      size: control,
                      icon: Icons.replay_10_rounded,
                      tooltip: 'Back 10 seconds',
                      onPressed: () => a.seekBy(-PlayerActions.seekStep),
                    ),
                  ValueListenableBuilder(
                    valueListenable: a.controls.playing,
                    builder: (context, playing, _) => PlayerControl(
                      size: control,
                      icon: playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      tooltip: playing ? 'Pause' : 'Play',
                      onPressed: () => a.togglePlay(acknowledge: false),
                    ),
                  ),
                  if (skip)
                    PlayerControl(
                      size: control,
                      icon: Icons.skip_next_rounded,
                      tooltip: widget.resolvingNext
                          ? 'Loading next episode'
                          : 'Next',
                      child: widget.resolvingNext
                          ? const SizedBox.square(
                              dimension: IconSizes.control,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                      onPressed: widget.resolvingNext
                          ? null
                          : widget.hasNext
                          ? a.next
                          : null,
                    ),
                ],
              ),
            ),
            if (item != null && !small)
              Positioned(
                left: Space.s8,
                right: Space.s8,
                bottom: Space.s8,
                child: Text(
                  itemLabel(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.label.copyWith(
                    color: context.player.foreground,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Below this height the card cannot fit full-size controls in rows.
  static const _roomy = 140.0;
  static const _smallControl = 36.0;
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.controls});

  final PlaybackControls controls;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: controls.buffered,
      builder: (context, downloaded, _) => ValueListenableBuilder(
        valueListenable: controls.duration,
        builder: (context, total, _) => ValueListenableBuilder(
          valueListenable: controls.position,
          builder: (context, position, _) {
            final ms = total.inMilliseconds;
            return CustomPaint(
              painter: SeekTrackPainter(
                colors: context.player,
                played: ms <= 0 ? 0 : position.inMilliseconds / ms,
                downloaded: downloaded,
                hover: null,
                active: 0,
                focused: false,
                flat: true,
              ),
            );
          },
        ),
      ),
    );
  }
}
