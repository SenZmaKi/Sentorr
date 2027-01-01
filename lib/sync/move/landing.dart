import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/launch.dart';
import '../../player/playback_controls.dart';
import '../../player/queue_builder.dart';
import '../../player/session.dart';
import '../../player/stream/offline_source.dart';
import '../../player/stream/stream_status.dart';
import '../../player/warm/provider.dart';
import '../commands/receiver.dart';
import '../link/link.dart';
import '../session/session_host.dart';
import 'commands.dart';
import 'offer.dart';
import 'play_on_request.dart';

final _log = Logger('sentorr.sync.move');

/// Why nothing starts on a device whose app is out of sight.
const notOpen = 'Open Sentorr on that device to play there.';

/// Opens the player on what is held and waits until it plays, or only has it
/// ready to when not [playing]. Throws, with
/// nothing left open, when it does not by [deadline] on the link's clock: by
/// then the other device may be about to go on.
Future<void> land(
  Ref ref, {
  required MoveOffer offer,
  required OfflineSource source,
  required SessionKey session,
  required Duration at,
  required bool playing,
  required Duration deadline,
}) async {
  final hub = ref.read(linkHubProvider);
  Duration left() => deadline - hub.now;
  if (left() <= Duration.zero) {
    throw const MoveProblem('That device took too long to answer.');
  }
  final player = ref.read(playerSessionProvider.notifier);
  final request = requestFor(offer.item);
  ref
      .read(sessionHostProvider)
      .openAs(request, id: session.id, epoch: session.epoch);
  player.play(
    request,
    queue: offer.queue,
    source: source,
    start: at,
    autoplay: playing,
  );
  final controls = _hold(ref, request);
  bool open() => identical(player.session?.request, request);
  final started = Completer<void>();
  void check() {
    if (started.isCompleted) return;
    final wanted = controls.local?.engine.intent.wanted ?? true;
    if (!open() || (playing && !wanted)) {
      // Closed or paused here already, which is the viewer's to do.
      started.complete();
    } else if (controls.status.value?.stage == StreamStage.failed) {
      started.completeError(
        MoveProblem(
          controls.status.value?.problem ?? 'The video did not open there.',
        ),
      );
    } else if ((controls.running.value || !playing) &&
        controls.status.value?.stage == StreamStage.streaming) {
      started.complete();
    }
  }

  final values = Listenable.merge([
    controls.running,
    controls.status,
    controls.playing,
    controls.session,
  ])..addListener(check);
  // After the player has the session and its wish to play.
  scheduleMicrotask(check);
  try {
    await started.future.timeout(
      left(),
      onTimeout: () =>
          throw const MoveProblem('The video took too long to start there.'),
    );
  } on Object {
    if (open()) {
      controls.local?.engine.silence().ignore();
      player.close();
    }
    rethrow;
  } finally {
    values.removeListener(check);
  }
}

/// Runs the player before its page is there, which waits for a frame that a
/// hidden window may never draw, and for as long as [request] is open.
PlaybackControls _hold(Ref ref, PlayRequest request) {
  final hold = ref.container.listen(localControlsProvider, (_, _) {});
  late final ProviderSubscription<PlayerSession?> session;
  session = ref.container.listen(playerSessionProvider, (_, now) {
    if (identical(now?.request, request)) return;
    session.close();
    // Not while the change is still being told to others.
    scheduleMicrotask(hold.close);
  });
  return hold.read();
}

/// Starts what another device asks for as Play here would.
CommandReply startHere(Ref ref, PlayOnRequest asked) {
  if (outOfSight(ref)) return const CommandReply.refused(notOpen);
  _log.info('Playing ${asked.request.subject.title} for another device');
  ref
      .read(sessionHostProvider)
      .openAs(asked.request, id: asked.session, epoch: 1);
  ref.read(playbackLaunchProvider.notifier).start(asked.request, at: asked.at);
  return const CommandReply.done();
}
