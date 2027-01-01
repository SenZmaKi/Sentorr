import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/linked/linked_player.dart';
import '../../player/session.dart';
import 'picture_in_picture.dart';

final _log = Logger('sentorr.player.view');

/// How the open player is presented.
enum PlayerView {
  /// A layer over the whole app.
  full,

  /// Docked in the app's corner; the app stays usable beneath it.
  mini,

  /// A small floating video window: the app's own on desktop, the system's
  /// Picture-in-Picture on Android.
  popOut,
}

final playerViewProvider = NotifierProvider<PlayerViewNotifier, PlayerView>(
  PlayerViewNotifier.new,
);

class PlayerViewNotifier extends Notifier<PlayerView> {
  @override
  PlayerView build() {
    // A new session opens full; a closed one leaves no pop-out behind.
    // Closing otherwise keeps the view, so the player fades out as it was
    // instead of flashing the full chrome on its way out.
    ref.listen(playerSessionProvider.select((s) => s?.request), (_, request) {
      if (request == null) {
        if (state != PlayerView.popOut) return;
        unawaited(PictureInPicture.instance.exit());
        state = PlayerView.mini;
      } else if (state == PlayerView.mini) {
        state = PlayerView.full;
      }
    });
    // Playback elsewhere shows up docked, in nobody's way, unless the viewer
    // opened it. One that moves between devices, this one included, stays as
    // it was.
    ref.listen(linkedPlaybackProvider, (was, now) {
      if (now == null ||
          now.handedOver ||
          was?.deviceId == now.deviceId ||
          was?.session.id == now.session.id) {
        return;
      }
      state = now.asked ? PlayerView.full : PlayerView.mini;
    });
    // The OS opens the window itself when leaving the app mid-playback and
    // closes it when the viewer taps back into the app.
    final changes = PictureInPicture.instance.changes.listen((active) {
      if (active) {
        state = PlayerView.popOut;
      } else if (state == PlayerView.popOut) {
        state = PlayerView.full;
      }
    });
    ref.onDispose(changes.cancel);
    final linked = ref.read(linkedPlaybackProvider);
    return linked == null || linked.asked ? PlayerView.full : PlayerView.mini;
  }

  /// Opens the player for what [deviceId] plays, unless something plays here.
  void openLinked(String deviceId) {
    if (ref.read(playerSessionProvider) != null) {
      _log.info('Not opening playback on $deviceId: something plays here');
    } else if (ref.read(linkedPlayerProvider.notifier).open(deviceId)) {
      state = PlayerView.full;
    }
  }

  void expand() {
    if (state == PlayerView.popOut) unawaited(PictureInPicture.instance.exit());
    state = PlayerView.full;
  }

  void minimize() {
    if (state == PlayerView.popOut) unawaited(PictureInPicture.instance.exit());
    state = PlayerView.mini;
  }

  /// Docks a player that covers the app, so what a link opens is seen.
  void uncover() {
    if (state == PlayerView.full && ref.read(playerOpenProvider)) {
      minimize();
    }
  }

  /// False when the platform has no pop-out or refused to open it.
  Future<bool> popOut() async {
    final pip = PictureInPicture.instance;
    if (state == PlayerView.popOut) return true;
    if (!pip.supported) return false;
    final previous = state;
    state = PlayerView.popOut;
    try {
      if (await pip.enter()) return true;
      _log.info('The system refused to pop the player out');
    } on Object catch (error, stack) {
      _log.warning('Could not pop the player out', error, stack);
      // Undoes whatever part of the window had already changed.
      await pip.exit().catchError((Object error) {
        _log.warning('Could not restore the window', error);
      });
    }
    state = previous;
    return false;
  }
}
