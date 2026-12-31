import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/session.dart';
import '../../../player/sleep_timer.dart';
import '../../../settings/notifier.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'credits_countdown.dart';
import 'player_actions.dart';
import 'player_ending.dart';
import 'focus_current.dart';
import 'player_layout.dart';
import 'player_ui.dart';
import 'remote_prompt.dart';
import 'skip_segments.dart';
import 'up_next_card.dart';

/// Shows [UpNextCard] over the closing seconds unless dismissed.
class UpNextSlot extends ConsumerWidget {
  const UpNextSlot({super.key, required this.session, required this.actions});

  final PlayerSession session;
  final PlayerActions actions;

  // Long items have credits worth skipping; short ones only a moment.
  static Duration _lead(Duration total) => total > const Duration(minutes: 10)
      ? const Duration(seconds: 30)
      : const Duration(seconds: 12);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    final settings = ref.watch(settingsProvider.select((s) => s.skip));
    final next = session.queue?.next;
    final controls = actions.controls;
    final sleep = controls.local == null ? null : ref.watch(sleepTimerProvider);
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
        valueListenable: controls.duration,
        builder: (context, total, _) => ValueListenableBuilder(
          valueListenable: controls.position,
          builder: (context, position, _) => SkipSegments(
            controls: controls,
            builder: (context, segments, ready) {
              final remaining = total - position;
              final inCredits = ready && segments.creditsAt(position) != null;
              // Skip credits takes this corner until the episode resumes.
              final resumes =
                  ready &&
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
                seekGeneration: controls.local?.engine.seekGeneration ?? 0,
              );
              final countdown =
                  // Whether it starts by itself is up to where it plays.
                  controls.local == null ||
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
                  transitionBuilder: promptTransition,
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
