import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/engine.dart';
import '../../../player/playback_controls.dart';
import '../../../settings/notifier.dart';
import '../../../skip/models.dart';
import '../../../skip/provider.dart';
import '../../components/buttons.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'focus_current.dart';
import 'menu_rows.dart';
import 'player_layout.dart';
import 'player_ui.dart';
import 'remote_prompt.dart';
import 'remote_scope.dart';

/// Over an intro, recap or credits, offers to jump past it, with the same
/// buttons and surface as the Up next card that shares its corner. With
/// auto-skip on, the button fills as it counts down and skips on its own unless
/// the viewer chooses to watch; the countdown holds while playback is paused.
class SkipButton extends StatefulWidget {
  const SkipButton({
    super.key,
    required this.kind,
    required this.autoDelay,
    required this.paused,
    required this.onSkip,
    required this.onWatch,
  });

  final SegmentKind kind;

  /// Null shows the button without counting down.
  final Duration? autoDelay;
  final bool paused;
  final VoidCallback onSkip, onWatch;

  @override
  State<SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<SkipButton>
    with SingleTickerProviderStateMixin {
  late final _countdown = AnimationController(
    vsync: this,
    duration: widget.autoDelay ?? Duration.zero,
  )..addStatusListener(_finished);

  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void didUpdateWidget(SkipButton old) {
    super.didUpdateWidget(old);
    if (old.autoDelay != widget.autoDelay) {
      _countdown.stop();
      _countdown.duration = widget.autoDelay ?? Duration.zero;
      _countdown.value = 0;
      _handled = false;
    }
    if (old.paused != widget.paused || old.autoDelay != widget.autoDelay) {
      _run();
    }
  }

  void _run() {
    if (_handled || widget.autoDelay == null) return;
    if (widget.paused) {
      _countdown.stop();
    } else {
      _countdown.forward();
    }
  }

  void _finished(AnimationStatus status) {
    if (status == AnimationStatus.completed) _handle(widget.onSkip);
  }

  void _handle(VoidCallback action) {
    if (_handled) return;
    _handled = true;
    _countdown.stop();
    action();
  }

  @override
  void dispose() {
    _countdown.dispose();
    super.dispose();
  }

  String get _noun => switch (widget.kind) {
    SegmentKind.intro => 'intro',
    SegmentKind.recap => 'recap',
    SegmentKind.credits || SegmentKind.postCredits => 'credits',
  };

  @override
  Widget build(BuildContext context) {
    final delay = widget.autoDelay;
    final steps = delay?.inSeconds ?? 0;
    final skip = AnimatedBuilder(
      animation: _countdown,
      builder: (context, _) {
        // With reduced motion the fill moves once a second.
        final value = reduceMotion(context) && steps > 0
            ? (_countdown.value * steps).floor() / steps
            : _countdown.value;
        final left = steps - (_countdown.value * steps).floor();
        final label = delay == null || widget.paused
            ? 'Skip $_noun'
            : 'Skip $_noun in $left';
        return SButton.primary(
          label: label,
          icon: Icons.fast_forward_rounded,
          // Even figures, so the button holds still as it counts.
          labelContent: Text(
            label,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          progress: delay == null ? null : value,
          onPressed: () => _handle(widget.onSkip),
        );
      },
    );
    // The surface keeps both controls distinct from any picture, in either
    // theme: a dark button alone would fade into a dark scene.
    return PlayerMenuSurface(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          skip,
          if (delay != null) ...[
            const SizedBox(width: Space.s4),
            SIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Watch $_noun',
              onPressed: () => _handle(widget.onWatch),
            ),
          ],
        ],
      ),
    );
  }
}

/// Places [SkipButton] above the bar while an intro or recap plays, or
/// credits with more of the episode after them. Only where the picture is:
/// finding them takes the file.
class SkipSlot extends ConsumerWidget {
  const SkipSlot({super.key, required this.controls, required this.engine});

  final PlaybackControls controls;

  /// The engine behind [controls], whose open file the segments are of.
  final PlaybackEngine engine;

  /// Too little left to be worth a button.
  static const _minimum = Duration(seconds: 3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    final detection = ref.watch(skipDetectionProvider);
    final settings = ref.watch(settingsProvider.select((s) => s.skip));
    return AnimatedPositioned(
      duration: reduceMotion(context) ? Duration.zero : Motion.panel,
      curve: Motion.change,
      right:
          context.clearOfEdges(Space.s24).right +
          MediaQuery.paddingOf(context).right,
      bottom: context.offerClearance,
      child: ValueListenableBuilder(
        valueListenable: detection.segments,
        builder: (context, segments, _) => ValueListenableBuilder(
          valueListenable: controls.running,
          builder: (context, running, _) => ValueListenableBuilder(
            valueListenable: controls.position,
            builder: (context, position, _) {
              final itemId = engine.streaming.item?.id;
              final credits = segments.creditsAt(position);
              final segment = credits ?? segments.at(position);
              final kind = segment?.kind;
              final end = credits == null
                  ? segment?.end
                  : segments.resumesAfterCredits(
                      position,
                      controls.duration.value,
                    );
              final roll = credits == null ? null : end;
              final handled = kind != null && ui.skipHandled(kind, to: roll);
              final offered = switch (kind) {
                SegmentKind.intro || SegmentKind.recap => !handled,
                // Still offered by hand once handled, but not counted down.
                SegmentKind.credits => end != null,
                _ => false,
              };
              final show =
                  detection.ready &&
                  segment != null &&
                  offered &&
                  (end == null || end - position > _minimum);
              final auto =
                  !handled &&
                  switch (kind) {
                    SegmentKind.intro => settings.autoSkipIntro,
                    SegmentKind.recap => settings.autoSkipRecap,
                    SegmentKind.credits => settings.autoSkipCredits,
                    _ => false,
                  };
              final id = show ? '${kind!.name}@${segment.start}' : null;
              return RemotePrompt(
                id: id,
                onDecline: () {
                  if (kind != null) ui.handleSkip(kind, to: roll);
                },
                child: AnimatedSwitcher(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : Motion.reveal,
                  switchInCurve: Motion.enter,
                  layoutBuilder: FocusCurrent.new,
                  transitionBuilder: promptTransition,
                  child: show
                      ? SkipButton(
                          key: ValueKey(id),
                          kind: kind!,
                          autoDelay: auto
                              ? Duration(seconds: settings.autoSkipDelaySeconds)
                              : null,
                          paused: !running,
                          onSkip: () {
                            // Outgoing switcher children can finish counting down
                            // after a seek or a decision to watch.
                            if (!detection.ready ||
                                engine.streaming.item?.id != itemId ||
                                (credits == null && ui.skipHandled(kind)) ||
                                !segment.contains(controls.position.value)) {
                              return;
                            }
                            ui.handleSkip(kind, to: roll);
                            if (end != null) controls.seek(end);
                          },
                          onWatch: () {
                            // With a remote, focus must not come back to a
                            // button that stays: Select would then skip.
                            final offer = PlayerRemoteScope.maybeOf(context)
                                ?.offer;
                            if (offer != null) return offer.decline();
                            ui.handleSkip(kind, to: roll);
                          },
                        )
                      : const SizedBox.shrink(key: ValueKey('none')),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
