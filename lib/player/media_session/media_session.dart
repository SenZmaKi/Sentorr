import 'dart:io';

import 'package:flutter/foundation.dart';

import 'action.dart';
import 'android.dart';
import 'state.dart';

export 'action.dart';
export 'state.dart';

/// The lock screen, media notification, headset buttons and, for playback
/// on another device, the volume buttons. Does nothing off Android.
abstract interface class MediaSession {
  static final MediaSession instance = !kIsWeb && Platform.isAndroid
      ? AndroidMediaSession()
      : const _NoMediaSession();

  /// Whether a state is showing, from [update] until [clear] or a dismissal.
  bool get active;

  /// Shows [state], starting the session if there is none.
  Future<void> update(MediaSessionState state);

  /// Ends the session and removes its notification.
  Future<void> clear();

  /// What the viewer pressed. Nothing has happened yet: act on it, then
  /// [update].
  Stream<MediaSessionAction> get actions;

  /// Whether Android keeps the app running in the background. False means
  /// it refused; the controls then last only as long as the app does. It is
  /// tried again when the app returns and on the next [update].
  Stream<bool> get background;
}

class _NoMediaSession implements MediaSession {
  const _NoMediaSession();

  @override
  bool get active => false;

  @override
  Future<void> update(MediaSessionState state) async {}

  @override
  Future<void> clear() async {}

  @override
  Stream<MediaSessionAction> get actions => const Stream.empty();

  @override
  Stream<bool> get background => const Stream.empty();
}
