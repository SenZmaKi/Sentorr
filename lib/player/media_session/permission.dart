import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../app/services.dart';
import '../../notifications/notification_service.dart';
import '../../shared/persistence/json_file_store.dart';

final _log = Logger('sentorr.player.media_session');

final controlsPromptProvider = Provider<ControlsPrompt>(
  (ref) => ControlsPrompt(
    JsonFileStore(ref.watch(appPathsProvider).controlsPromptFile),
    ref.watch(notificationServiceProvider),
  ),
);

/// Asks for notifications, where Android puts its playback controls, once
/// ever: as the viewer returns from having left something playing, which is
/// when those controls first matter and nothing is interrupted by it.
class ControlsPrompt {
  ControlsPrompt(this._store, this._notifications);

  final JsonFileStore _store;
  final NotificationService _notifications;
  bool _left = false, _settled = false;

  /// [showing]: whether playback has controls outside the app.
  Future<void> lifecycleChanged(
    AppLifecycleState state, {
    required bool showing,
  }) async {
    if (_settled) return;
    if (state != AppLifecycleState.resumed) {
      _left |= showing && state == AppLifecycleState.paused;
      return;
    }
    if (!_left) return;
    _settled = true;
    try {
      if (await _notifications.systemPermission() != false) return;
      if ((await _store.read())?['asked'] == true) return;
      // First, so nothing that goes wrong can make it ask again.
      await _store.write({'asked': true});
      await _notifications.requestPermission();
    } on Exception catch (error) {
      _log.info('Could not ask to show playback controls: $error');
    }
  }
}
