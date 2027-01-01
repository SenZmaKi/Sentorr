import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../settings/notifier.dart';
import '../../settings/sound_settings.dart';
import '../../settings/streaming_settings.dart';
import '../../shared/app_lifecycle.dart';
import '../engine_settings.dart';
import '../lifecycle.dart';
import '../session.dart';
import 'warm_playback.dart';
import 'warm_request.dart';

/// Prepares playback that may move to this device; see [WarmPlayback].
final warmPlaybackProvider = Provider<WarmPlayback>((ref) {
  final warm = WarmPlayback(
    refusal: () => ref.read(playerSessionProvider) != null
        ? 'Something else plays here.'
        : _background(ref.read(AppLifecycleNotifier.provider))
        ? 'Sentorr is not open there.'
        : null,
    create: (request, adopted) {
      final engine = createPlaybackEngine(
        ref,
        adjust: (s) => adopted() ? s : _silent(s, request),
        saves: adopted,
      );
      // MediaKit makes its output after the next frame without asking for one,
      // and holds a lock every player shares until then. A page at rest, or a
      // hidden window, draws none by itself.
      engine.video;
      WidgetsBinding.instance.scheduleForcedFrame();
      return engine;
    },
  );
  // Through the container: this provider's own listeners rest while no widget
  // watches it.
  final session = ref.container.listen(
    playerSessionProvider,
    (_, session) => warm.sessionChanged(session),
  );
  // Android takes a hidden app's video surface away, and may stop the app.
  final lifecycle = ref.container.listen(AppLifecycleNotifier.provider, (
    _,
    state,
  ) {
    if (_background(state)) warm.drop('the app went to the background');
  });
  final players = ref.read(playerLifecycleProvider)..register(warm.close);
  ref.onDispose(() {
    session.close();
    lifecycle.close();
    players.unregister(warm.close);
    warm.close();
  });
  return warm;
});

bool _background(AppLifecycleState state) =>
    Platform.isAndroid &&
    state != AppLifecycleState.resumed &&
    state != AppLifecycleState.inactive;

/// Whether playback asked for from elsewhere could not start here now, since
/// the app is out of sight.
bool outOfSight(Ref ref) {
  final state = ref.read(AppLifecycleNotifier.provider);
  return _background(state) ||
      (state != AppLifecycleState.resumed &&
          ref.read(settingsProvider).streaming.pauseOnFocusLoss);
}

/// A few seconds of the largest films.
const _heldMiB = 16;

/// This device's settings with what [request] brings. Passed-through sound
/// waits for playback: it can take the output from other apps as it opens.
/// It reads only what starting takes, as it may never play and the device that
/// sends it is still playing.
StreamingSettings _silent(StreamingSettings s, WarmRequest request) {
  final playback = request.applyTo(s.playback);
  return s.copyWith(
    playerForwardBufferMiB: min(s.playerForwardBufferMiB, _heldMiB),
    playback: playback.sound.channels == SoundChannels.passthrough
        ? playback.copyWith(
            sound: playback.sound.copyWith(channels: SoundChannels.auto),
          )
        : playback,
  );
}
