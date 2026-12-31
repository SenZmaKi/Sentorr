import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/playback_controls.dart';
import '../../../shared/app_lifecycle.dart';
import '../../shared/picture_in_picture.dart';
import 'player_actions.dart';

/// Keeps the system's picture-in-picture window in step with the player.
mixin PlayerPip<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  PlaybackControls get controls;
  PlayerActions get actions;

  /// The window closing is either the viewer expanding it, which brings the
  /// app back to the foreground, or dismissing it, which sends the app to
  /// the background: the next lifecycle change says which.
  bool _closing = false;

  List<StreamSubscription<Object?>> listenToPip() => [
    PictureInPicture.instance.actions.listen(_onAction),
    PictureInPicture.instance.changes
        .where((active) => !active)
        .listen((_) => _awaitOutcome()),
  ];

  void _awaitOutcome() {
    final lifecycle = ref.read(AppLifecycleNotifier.provider);
    if (lifecycle == AppLifecycleState.resumed) return;
    _closing = true;
    Future<void>.delayed(const Duration(seconds: 2), () => _closing = false);
  }

  void settlePip(AppLifecycleState lifecycle) {
    if (!_closing || lifecycle == AppLifecycleState.inactive) return;
    _closing = false;
    if (lifecycle != AppLifecycleState.resumed) {
      unawaited(controls.pause());
    }
  }

  void _onAction(PipAction action) {
    switch (action) {
      case PipAction.previous:
        actions.previous();
      case PipAction.playPause:
        actions.togglePlay(acknowledge: false);
      case PipAction.next:
        actions.next();
    }
  }

  /// Keeps the OS window's buttons in step, and lets leaving the app while
  /// playing open it.
  void syncPip() {
    if (controls.local == null) return;
    final session = controls.session.value;
    unawaited(
      PictureInPicture.instance.sync(
        session == null
            ? null
            : PipControls(
                playing: controls.playing.value,
                hasNext: session.queue?.next != null,
              ),
      ),
    );
  }
}
