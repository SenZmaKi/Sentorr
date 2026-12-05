import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../discord/activity.dart';
import '../discord/presence.dart';
import '../settings/notifier.dart';
import 'engine.dart';

/// Mirrors what the mounted player is playing to the Discord profile while
/// the setting is on, and clears it when the player closes.
void registerDiscordPresence(Ref ref, PlaybackEngine engine) {
  if (!discordPresenceSupported) return;
  final presence = ref.read(discordPresenceProvider);
  var enabled = ref.read(settingsProvider).window.discordPresence;
  // When playback would have started had it run without pauses or seeks.
  DateTime? startedAt;

  void update() {
    final item = engine.streaming.item;
    final state = engine.state;
    if (!enabled || item == null || state.completed) {
      startedAt = null;
      presence.show(null);
      return;
    }
    // Kept unless it drifts, so frequent status changes resend nothing.
    final now = DateTime.now().subtract(state.position);
    final at = startedAt;
    startedAt = !state.playing
        ? null
        : (at == null || _drifted(now, at) ? now : at);
    presence.show(
      discordActivity(item, startedAt: startedAt, duration: state.duration),
    );
  }

  // Positions tick constantly; only a seek or stall moves the bar.
  void onPosition(Duration position) {
    final at = startedAt;
    if (at != null && _drifted(DateTime.now().subtract(position), at)) {
      update();
    }
  }

  final subscriptions = [
    engine.stream.playing.listen((_) => update()),
    engine.stream.duration.listen((_) => update()),
    engine.stream.completed.listen((_) => update()),
    engine.stream.position.listen(onPosition),
  ];
  engine.streaming.status.addListener(update);
  ref.listen(settingsProvider.select((s) => s.window.discordPresence), (
    _,
    next,
  ) {
    enabled = next;
    update();
  });
  ref.onDispose(() {
    engine.streaming.status.removeListener(update);
    for (final s in subscriptions) {
      unawaited(s.cancel());
    }
    presence.show(null);
  });
  update();
}

bool _drifted(DateTime a, DateTime b) =>
    a.difference(b).abs() > const Duration(seconds: 3);
