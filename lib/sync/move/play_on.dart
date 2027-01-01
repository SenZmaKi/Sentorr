import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/linked/linked_player.dart';
import '../../player/queue_builder.dart';
import '../../shared/errors/error_reports.dart';
import '../commands/sender.dart';
import '../places.dart';
import '../session/linked_sessions.dart';
import '../session/session_claim.dart';
import 'commands.dart';
import 'place_state.dart';
import 'play_on_request.dart';

final _log = Logger('sentorr.sync.move');

/// Starts a title on another device, with the remote for it here.
final playOnProvider = NotifierProvider<PlayOn, PlaceState>(PlayOn.new);

class PlayOn extends Notifier<PlaceState> {
  /// Finding a source there may need the viewer to choose one.
  static const patience = Duration(minutes: 3);

  int _asked = 0;
  void Function()? _stopWaiting;

  @override
  PlaceState build() {
    ref.onDispose(() => _stopWaiting?.call());
    return const PlaceState();
  }

  /// [at] is where the viewer left off.
  Future<void> start(
    PlaybackPlace place,
    PlayRequest request, {
    Duration? at,
  }) async {
    final asked = ++_asked;
    _stopWaiting?.call();
    state = PlaceState(preparing: place.id);
    final session = SessionClaim.fresh().id;
    final result = await ref
        .read(commandSenderProvider)
        .send(
          place.id,
          MoveCommand.play,
          arguments: PlayOnRequest(session, request, at: at).toJson(),
        );
    if (!ref.mounted || asked != _asked) return;
    if (!result.isDone) {
      return _fail(place, result.reason ?? 'That device did not answer.');
    }
    _await(place, session);
  }

  /// For a series whose next episode could not be looked up.
  void unknown(PlaybackPlace place) =>
      _fail(place, "Couldn't find where you left off. Try again.");

  void _fail(PlaybackPlace place, String reason) {
    state = PlaceState(failure: (placeId: place.id, reason: reason));
    ErrorReports.report("Couldn't play on ${place.name}", MoveProblem(reason));
  }

  /// Shows the remote once it opens there.
  void _await(PlaybackPlace place, String session) {
    void done() {
      _stopWaiting?.call();
      _stopWaiting = null;
      state = const PlaceState();
    }

    void look() {
      if (ref.read(linkedSessionsProvider)[place.id]?.id != session) return;
      done();
      ref.read(linkedPlayerProvider.notifier).open(place.id);
    }

    final timer = Timer(patience, () {
      _log.info('${place.name} did not start what it was asked to');
      done();
    });
    final sessions = ref.container.listen(
      linkedSessionsProvider,
      (_, _) => look(),
    );
    _stopWaiting = () {
      timer.cancel();
      sessions.close();
    };
    look();
  }
}
