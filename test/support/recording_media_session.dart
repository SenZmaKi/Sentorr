import 'dart:async';

import 'package:sentorr/player/media_session/media_session.dart';

/// The system's media controls: keeps what they are told, and is pressed.
class RecordingMediaSession implements MediaSession {
  final updates = <MediaSessionState>[];
  int clears = 0;
  final _actions = StreamController<MediaSessionAction>.broadcast(sync: true);

  MediaSessionState get shown => updates.last;

  /// As Android does, a dismissal ends the session before Dart hears of it.
  void press(MediaSessionAction action) {
    if (action is MediaSessionDismissed) active = false;
    _actions.add(action);
  }

  @override
  bool active = false;

  @override
  Future<void> update(MediaSessionState state) async {
    active = true;
    updates.add(state);
  }

  @override
  Future<void> clear() async {
    active = false;
    clears++;
  }

  @override
  Stream<MediaSessionAction> get actions => _actions.stream;
  @override
  Stream<bool> get background => const Stream.empty();
}
