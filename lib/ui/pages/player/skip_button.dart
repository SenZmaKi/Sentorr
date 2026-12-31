import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/engine.dart';
import '../../../settings/notifier.dart';
import '../../../skip/models.dart';
import '../../../skip/provider.dart';
import '../../components/interactive.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'focus_current.dart';
import 'player_layout.dart';
import 'player_ui.dart';
import 'player_value.dart';
import 'remote_prompt.dart';

/// Over an intro, recap or credits, offers to jump past it. With auto-skip on, the
/// button fills as it counts down and skips on its own unless the viewer
/// chooses to watch; the countdown holds while playback is paused.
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
    final colors = context.player;
    final delay = widget.autoDelay;
    final steps = delay?.inSeconds ?? 0;
    final height = context.density.control;
    // A pill on the same backdrop as the seek bar's time bubble, so it
    // reads on any picture in both themes.
    Widget layers(InteractionState s, double fill, Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(Radii.full),
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: colors.controlSurface)),
          if (fill > 0)
            Positioned.fill(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: fill.clamp(0, 1),
                  heightFactor: 1,
                  child: ColoredBox(
                    color: colors.foreground.withValues(alpha: 0.2),
                  ),
                ),
              ),
            ),
          if (s.hovered || s.pressed)
            Positioned.fill(
              child: ColoredBox(
                color: s.pressed ? colors.statePressed : colors.stateHover,
              ),
            ),
          child,
        ],
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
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
            return Interactive(
              onTap: () => _handle(widget.onSkip),
              semanticLabel: label,
              borderRadius: Radii.full,
              focusColor: colors.focus,
              builder: (context, s) => layers(
                s,
                delay == null ? 0 : value,
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: height),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.s16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fast_forward_rounded,
                          size: IconSizes.control,
                          color: colors.foreground,
                        ),
                        const SizedBox(width: Space.s8),
                        Text(
                          label,
                          style: context.type.label.copyWith(
                            color: colors.foreground,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (delay != null) ...[
          const SizedBox(width: Space.s8),
          Tooltip(
            message: 'Watch $_noun',
            child: Interactive(
              onTap: () => _handle(widget.onWatch),
              semanticLabel: 'Watch $_noun',
              borderRadius: Radii.full,
              focusColor: colors.focus,
              builder: (context, s) => layers(
                s,
                0,
                SizedBox.square(
                  dimension: height,
                  child: Icon(
                    Icons.close_rounded,
                    size: IconSizes.control,
                    color: colors.foreground,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Places [SkipButton] above the bar while an intro or recap plays, or
/// credits with more of the episode after them.
class SkipSlot extends ConsumerWidget {
  const SkipSlot({super.key, required this.engine});

  final PlaybackEngine engine;

  /// Too little left to be worth a button.
  static const _minimum = Duration(seconds: 3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    final detection = ref.watch(skipDetectionProvider);
    final settings = ref.watch(settingsProvider.select((s) => s.skip));
    final p = engine.player;
    return Positioned(
      right:
          context.clearOfEdges(Space.s24).right +
          MediaQuery.paddingOf(context).right,
      bottom: context.playerLayout.barClearance(
        floatingBars: context.player.floatingBars,
      ),
      child: ValueListenableBuilder(
        valueListenable: detection.segments,
        builder: (context, segments, _) => PlayerValue(
          stream: p.stream.playing,
          initial: p.state.playing,
          builder: (context, playing) => PlayerValue(
            stream: p.stream.position,
            initial: p.state.position,
            builder: (context, position) {
              final itemId = engine.streaming.item?.id;
              final credits = segments.creditsAt(position);
              final segment = credits ?? segments.at(position);
              final kind = segment?.kind;
              final end = credits == null
                  ? segment?.end
                  : segments.resumesAfterCredits(position, p.state.duration);
              final offered = switch (kind) {
                SegmentKind.intro ||
                SegmentKind.recap => !ui.skipHandled(kind!),
                // Credits can roll more than once, so each roll is offered.
                SegmentKind.credits => end != null,
                _ => false,
              };
              final show =
                  detection.ready &&
                  segment != null &&
                  offered &&
                  (end == null || end - position > _minimum);
              final auto =
                  show && kind == SegmentKind.intro && settings.autoSkipIntro;
              final id = show ? '${kind!.name}@${segment.start}' : null;
              return RemotePrompt(
                id: id,
                onDecline: () {
                  if (kind != null) ui.handleSkip(kind);
                },
                child: AnimatedSwitcher(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : Motion.reveal,
                  switchInCurve: Motion.enter,
                  layoutBuilder: FocusCurrent.new,
                  child: show
                      ? SkipButton(
                          key: ValueKey(id),
                          kind: kind!,
                          autoDelay: auto
                              ? Duration(seconds: settings.autoSkipDelaySeconds)
                              : null,
                          paused: !playing,
                          onSkip: () {
                            // Outgoing switcher children can finish counting down
                            // after a seek or a decision to watch.
                            if (!detection.ready ||
                                engine.streaming.item?.id != itemId ||
                                (credits == null && ui.skipHandled(kind)) ||
                                !segment.contains(p.state.position)) {
                              return;
                            }
                            ui.handleSkip(kind);
                            if (end != null) engine.seek(end);
                          },
                          onWatch: () => ui.handleSkip(kind),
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
