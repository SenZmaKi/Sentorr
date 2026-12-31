import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/playback_controls.dart';
import '../../../player/sleep_timer.dart';
import '../../../settings/notifier.dart';
import '../../../skip/provider.dart';
import '../../shared/player_view.dart';
import 'player_layout.dart';
import 'player_ui.dart';

/// Whether the item after this one starts on its own: what an ending does
/// and what the Up next card and its compact stand-in promise.
bool advancesOnItsOwn({
  required bool autoPlayNext,
  required bool dismissed,
  required SleepTimer? sleep,
}) => autoPlayNext && !dismissed && sleep?.endOfItem != true;

/// What the player page does as an item ends: moves to the next one, or
/// stops on the end screen.
mixin PlayerEnding<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  PlaybackControls get controls;
  PlayerUi get ui;

  /// The end screen shows.
  bool get ended => _ended;
  bool _ended = false;
  set ended(bool value) {
    _ended = value;
    endedChanged();
  }

  void endedChanged();

  /// Item already advanced past its credits, so a late position event
  /// cannot skip a second item.
  String? _advancedFrom;

  void onCompleted() {
    if (!mounted) return;
    if (!controls.completed.value) {
      // Seeking back from the end also calls off a next item on its way.
      if (ended) stayOnItem();
      return;
    }
    final local = controls.local;
    // What follows is up to the device it plays on.
    if (local == null) return setState(() => ended = true);
    // Advancing at credits changes the queue before the old file stops.
    // Its final completion event must not advance the replacement too.
    final session = controls.session.value;
    if (local.engine.streaming.item?.id != session?.current?.id) return;
    final claimed = ref.read(sleepTimerProvider.notifier).consumeEndOfItem();
    // The Up next card already counted down the closing seconds, so the
    // next item simply starts. The end screen is only for when the viewer
    // waved the card away, the sleep timer claimed the ending, or nothing
    // follows yet; one still being fetched starts once it arrives.
    final advance =
        !claimed &&
        ref.read(settingsProvider).skip.autoPlayNext &&
        !ui.upNextDismissed;
    final queue = session?.queue;
    if (advance && queue?.next != null) return local.session.next();
    if (advance && (session!.resolving || queue?.canExtend == true)) {
      local.session.next();
    }
    setState(() => ended = true);
  }

  /// With credits detected, the next item starts once the credits
  /// countdown ends instead of waiting for the file to end.
  void onCreditsPosition() {
    final local = controls.local;
    if (!mounted || local == null) return;
    final position = controls.position.value;
    final session = controls.session.value;
    final current = session?.current?.id;
    if (current == null || current == _advancedFrom) return;
    if (session?.queue?.next == null) return;
    if (!advancesOnItsOwn(
      autoPlayNext: ref.read(settingsProvider).skip.autoPlayNext,
      dismissed: ui.upNextDismissed,
      sleep: ref.read(sleepTimerProvider),
    )) {
      return;
    }
    final detection = ref.read(skipDetectionProvider);
    if (!detection.ready) return;
    final at = ui.credits.nextItemAt(
      detection.segments.value,
      ref.read(settingsProvider).skip,
      position,
      duration: controls.duration.value,
      seekGeneration: local.engine.seekGeneration,
      // Compact layouts, mini players and open panels hide Up next.
      // Keep playing until the end unless the viewer can dismiss it.
      offered:
          ref.read(playerViewProvider) == PlayerView.full &&
          context.playerLayout.showUpNextCard &&
          ui.panel == PlayerPanel.none,
    );
    if (at == null || position < at) return;
    _advancedFrom = current;
    local.session.next();
  }

  void replay() {
    stayOnItem();
    unawaited(controls.seek(Duration.zero));
    unawaited(controls.play());
  }

  void stayOnItem() {
    controls.local?.session.cancelAdvance();
    setState(() => ended = false);
  }

  void itemChanged() {
    _advancedFrom = null;
    setState(() => ended = false);
    ui.itemChanged();
  }
}
