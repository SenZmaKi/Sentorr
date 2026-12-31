import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

final _log = Logger('sentorr.player.compatibility');

bool compatibilityPlayerInitializing(Player player) {
  final platform = player.platform;
  return platform != null &&
      (!platform.completer.isCompleted ||
          (platform.isVideoControllerAttached &&
              !platform.videoControllerCompleter.isCompleted));
}

/// MediaKit's NativePlayer.dispose acquires a shared player lock before
/// waiting for initialization. A failed texture registration can leave that
/// wait pending indefinitely, so wait outside the lock first. A timed-out
/// probe schedules this cleanup without waiting for it or trying another
/// candidate.
Future<void> disposeCompatibilityTestPlayer(Player player) async {
  try {
    final platform = player.platform;
    await platform?.waitForPlayerInitialization;
    await platform?.waitForVideoControllerInitializationIfAttached;
    await player.dispose();
  } catch (error, stack) {
    _log.warning('Could not dispose compatibility test player', error, stack);
  }
}
