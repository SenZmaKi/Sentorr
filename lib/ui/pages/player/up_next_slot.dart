import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/engine.dart';
import '../../../player/session.dart';
import '../../../player/sleep_timer.dart';
import '../../../settings/notifier.dart';
import '../../../skip/provider.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'credits_countdown.dart';
import 'player_actions.dart';
import 'player_ending.dart';
import 'focus_current.dart';
import 'player_layout.dart';
import 'player_ui.dart';
import 'player_value.dart';
import 'remote_prompt.dart';
import 'up_next_card.dart';

/// Shows [UpNextCard] over the closing seconds unless dismissed.
class UpNextSlot extends ConsumerWidget {
  const UpNextSlot({
    super.key,
    required this.engine,
    required this.session,
    required this.actions,
  });

  final PlaybackEngine engine;
  final PlayerSession session;
  final PlayerActions actions;

  // Long items have credits worth skipping; short ones only a moment.
  static Duration _lead(Duration total) => total > const Duration(minutes: 10)
      ? const Duration(seconds: 30)
      : const Duration(seconds: 12);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    final detection = ref.watch(skipDetectionProvider);
    final settings = ref.watch(settingsProvider.select((s) => s.skip));
    final sleep = ref.watch(sleepTimerProvider);
    final next = session.queue?.next;
    final p = engine.player;
    // Fixed above the bar whether or not it shows: a card that moves with
    // the chrome would drag its hover preview along.
    return Positioned(
      // Clear of a landscape phone's cut-out on that side.
      right:
          context.clearOfEdges(Space.s24).right +
          MediaQuery.paddingOf(context).right,
      bottom: context.playerLayout.barClearance(
        floatingBars: context.player.floatingBars,
      ),
      child: ValueListenableBuilder(
        valueListenable: detection.segments,
        builder: (context, segments, _) => PlayerValue(
          stream: p.stream.duration,
          initial: p.state.duration,
          builder: (context, total) => PlayerValue(
            stream: p.stream.position,
            initial: p.state.position,
            builder: (context, position) {
              final remaining = total - position;
              final inCredits =
                  detection.ready && segments.creditsAt(position) != null;
              // Skip credits takes this corner until the episode resumes.
              final resumes =
                  detection.ready &&
                  segments.resumesAfterCredits(position, total) != null;
              final show =
                  total > Duration.zero &&
                  !ui.upNextDismissed &&
                  !resumes &&
                  remaining > Duration.zero &&
                  (inCredits || remaining <= _lead(total));
              // Counts down to the credits countdown's end when credits
              // are known, otherwise to the end of the file.
              final at = ui.credits.nextItemAt(
                segments,
                settings,
                position,
                duration: total,
                seekGeneration: engine.seekGeneration,
              );
              final countdown =
                  !advancesOnItsOwn(
                    autoPlayNext: settings.autoPlayNext,
                    dismissed: ui.upNextDismissed,
                    sleep: sleep,
                  )
                  ? null
                  : at != null && inCredits
                  ? (at - position < Duration.zero
                        ? Duration.zero
                        : at - position)
                  : remaining;
              final progress = countdown != null && at != null && inCredits
                  ? 1 -
                        countdown.inMilliseconds /
                            creditsCountdown.inMilliseconds
                  : null;
              final id = show ? next?.id ?? 'loading-next' : null;
              return RemotePrompt(
                id: id,
                onDecline: ui.dismissUpNext,
                child: AnimatedSwitcher(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : Motion.reveal,
                  switchInCurve: Motion.enter,
                  layoutBuilder: FocusCurrent.new,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0.04, 0),
                        end: Offset.zero,
                      ).animate(a),
                      child: child,
                    ),
                  ),
                  child: show
                      ? UpNextCard(
                          key: ValueKey(id),
                          item: next,
                          remaining: countdown,
                          progress: progress,
                          stopping: sleep?.endOfItem == true,
                          onPlay: actions.next,
                          onPlayItem: actions.play,
                          onDismiss: ui.dismissUpNext,
                          onDock: actions.minimize,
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
