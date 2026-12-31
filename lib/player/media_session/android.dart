import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import 'media_session.dart';

final _log = Logger('sentorr.player.media_session');

/// Android's media session, through `MediaSessionHost.kt`.
class AndroidMediaSession implements MediaSession {
  AndroidMediaSession() {
    _channel.setMethodCallHandler((call) async => _receive(call));
  }

  final _channel = const MethodChannel('sentorr/media_session');
  final _actions = StreamController<MediaSessionAction>.broadcast();
  final _background = StreamController<bool>.broadcast();
  bool _active = false;

  /// Sent already, so later states leave it out. A new session has none.
  Uint8List? _artwork;

  @override
  bool get active => _active;

  @override
  Stream<MediaSessionAction> get actions => _actions.stream;

  @override
  Stream<bool> get background => _background.stream;

  @override
  Future<void> update(MediaSessionState state) async {
    final artworkChanged = !identical(state.artwork, _artwork);
    _active = true;
    _artwork = state.artwork;
    final sent = await _invoke('update', {
      ...state.toMessage(),
      if (artworkChanged) 'artwork': state.artwork,
    });
    // Sent again with the next state, unless a newer one replaced it.
    if (!sent && identical(_artwork, state.artwork)) _artwork = null;
  }

  @override
  Future<void> clear() async {
    if (!_active) return;
    _ended();
    await _invoke('clear');
  }

  void _ended() {
    _active = false;
    _artwork = null;
  }

  void _receive(MethodCall call) {
    if (call.method == 'background') {
      final {'held': bool held, 'reason': String? reason} =
          call.arguments as Map;
      if (held) {
        _log.info('Android keeps playback controls running in the background');
      } else {
        _log.warning('Android refused the playback service: $reason');
      }
      _background.add(held);
      return;
    }
    final action = MediaSessionAction.parse(call.method, call.arguments);
    if (action == null) {
      _log.warning('Unknown media session message: ${call.method}');
      return;
    }
    if (action is MediaSessionDismissed) {
      _log.info('The app was dismissed; its media session ended');
      _ended();
    }
    _actions.add(action);
  }

  /// Playback goes on without the system's controls, so failures only log.
  Future<bool> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
      return true;
    } on PlatformException catch (error, stack) {
      _log.warning('Media session $method failed', error, stack);
    } on MissingPluginException catch (error, stack) {
      _log.warning('Media session $method failed', error, stack);
    }
    return false;
  }
}
