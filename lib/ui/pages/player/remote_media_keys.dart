import 'dart:async';

import 'package:flutter/services.dart';

import 'player_actions.dart';

/// The transport buttons of a TV remote. The app has no media session, so
/// Android delivers them as ordinary keys; taking them here, both down and
/// up, also keeps the system from passing them on to another app's.
class RemoteMediaKeys {
  RemoteMediaKeys(this.actions, {required this.scrub});

  final PlayerActions actions;
  final void Function(int direction, {bool repeat}) scrub;

  static final _keys = {
    LogicalKeyboardKey.mediaPlayPause,
    LogicalKeyboardKey.mediaPlay,
    LogicalKeyboardKey.mediaPause,
    LogicalKeyboardKey.mediaStop,
    LogicalKeyboardKey.mediaRewind,
    LogicalKeyboardKey.mediaSkipBackward,
    LogicalKeyboardKey.mediaFastForward,
    LogicalKeyboardKey.mediaSkipForward,
    LogicalKeyboardKey.mediaTrackNext,
    LogicalKeyboardKey.mediaTrackPrevious,
  };

  /// Whether [event] was one of them.
  bool handle(KeyEvent event) {
    final key = event.logicalKey;
    if (!_keys.contains(key)) return false;
    if (event is KeyUpEvent) return true;
    final repeat = event is KeyRepeatEvent;
    switch (key) {
      case LogicalKeyboardKey.mediaRewind ||
          LogicalKeyboardKey.mediaSkipBackward:
        scrub(-1, repeat: repeat);
      case LogicalKeyboardKey.mediaFastForward ||
          LogicalKeyboardKey.mediaSkipForward:
        scrub(1, repeat: repeat);
      case _ when repeat:
        break;
      case LogicalKeyboardKey.mediaPlayPause:
        actions.togglePlay();
      case LogicalKeyboardKey.mediaPlay:
        if (!actions.controls.playing.value) actions.togglePlay();
      case LogicalKeyboardKey.mediaPause:
        if (actions.controls.playing.value) actions.togglePlay();
      case LogicalKeyboardKey.mediaStop:
        unawaited(actions.close());
      case LogicalKeyboardKey.mediaTrackNext:
        final queue = actions.controls.session.value?.queue;
        if (queue?.next != null || queue?.canExtend == true) actions.next();
      case LogicalKeyboardKey.mediaTrackPrevious:
        actions.previous();
    }
    return true;
  }
}
