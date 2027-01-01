import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/linked/linked_player.dart';
import '../../player/session.dart';
import '../../shared/errors/error_reports.dart';
import '../commands/sender.dart';
import '../devices.dart';
import '../places.dart';
import '../session/session_host.dart';
import '../session/shared_session.dart';
import 'commands.dart';
import 'place_state.dart';
import 'target.dart';

export 'place_state.dart';

final _log = Logger('sentorr.sync.move');

/// Moves what plays, here or elsewhere, to the place the viewer chooses.
final moveProvider = NotifierProvider<MoveNotifier, PlaceState>(
  MoveNotifier.new,
);

class MoveNotifier extends Notifier<PlaceState> {
  /// Enough for a video nothing had opened yet, and one more command.
  static const _patience = Duration(seconds: 45);

  /// What may move, for as long as the picker is open.
  MoveFrom? _offered;
  final _prepared = <String>{};
  ({String place, MoveFrom from})? _choice;
  ({String placeId, String reason})? _failure;

  String get _here => ref.read(devicesProvider).identity.id;

  @override
  PlaceState build() {
    ref.listen(
      linkedPlaybackProvider.select((l) => l?.deviceId),
      (_, _) => _update(),
    );
    return _read();
  }

  PlaceState _read() => PlaceState(
    current: ref.read(linkedPlaybackProvider)?.deviceId,
    preparing: _choice?.place,
    failure: _failure,
  );

  void _update() => state = _read();

  /// What the player shows, wherever it is.
  MoveFrom? _playing() {
    if (ref.read(playerSessionProvider) != null) {
      final session = ref.read(sessionHostProvider).current;
      return session == null ? null : MoveFrom(_here, session);
    }
    return switch (ref.read(linkedPlaybackProvider)) {
      final linked? => _at(linked.deviceId, linked.session),
      null => null,
    };
  }

  MoveFrom _at(String device, SharedSession session) =>
      MoveFrom(device, (id: session.id, epoch: session.epoch));

  /// The picker opened: every place that could take over gets ready to.
  void opened() {
    _failure = null;
    final from = _offered = _playing();
    if (from != null && _choice == null) {
      final idle = ref.read(playerSessionProvider) == null;
      for (final place in ref.read(playbackPlacesProvider)) {
        if (place.id == from.device ||
            !place.choosable ||
            !(place.isHere ? idle : place.session == null)) {
          continue;
        }
        _prepared.add(place.id);
        unawaited(_prepare(place, from));
      }
    }
    _update();
  }

  Future<void> _prepare(PlaybackPlace place, MoveFrom from) async {
    final problem = await _ask(place, MoveCommand.prepare, from);
    if (problem == null ||
        !ref.mounted ||
        _offered != from ||
        !_prepared.contains(place.id)) {
      return;
    }
    _failure = (placeId: place.id, reason: problem);
    _update();
  }

  /// The picker closed on [chosen], so the others need not wait.
  void closed(PlaybackPlace? chosen) {
    final from = _offered;
    _offered = null;
    for (final id in _prepared) {
      if (from != null && id != chosen?.id) _drop(id, from);
    }
    _prepared.clear();
    if (_choice == null && _failure != null) {
      _failure = null;
      _update();
    }
  }

  /// Moves what plays to [place]; where it already is takes back a choice
  /// still under way.
  Future<void> choose(PlaybackPlace place) async {
    final from = _offered ?? _playing();
    if (from == null) {
      _log.info('Nothing to move to ${place.name}');
      return;
    }
    await move(from, place);
  }

  /// Brings what [deviceId] plays to this device.
  Future<void> bringHere(String deviceId, SharedSession session) async {
    final here = ref.read(playbackPlacesProvider).firstWhere((p) => p.isHere);
    await move(_at(deviceId, session), here);
  }

  Future<void> move(MoveFrom from, PlaybackPlace place) async {
    if (_choice case final choice?) {
      if (choice.place == place.id && choice.from == from) return;
      _drop(choice.place, choice.from);
    }
    _choice = null;
    _failure = null;
    if (place.id == from.device) return _update();
    _log.info('Moving playback from ${from.device} to ${place.id}');
    final choice = _choice = (place: place.id, from: from);
    _update();
    final problem = await _ask(place, MoveCommand.here, from);
    if (!ref.mounted || !identical(_choice, choice)) return;
    _choice = null;
    if (problem != null) {
      _failure = (placeId: place.id, reason: problem);
      // The picker has gone by now, and the player's bars may have too.
      ErrorReports.report(
        "Couldn't play on ${place.isHere ? 'this device' : place.name}",
        MoveProblem(problem),
      );
    }
    _update();
  }

  /// Null when [place] did it, or why it did not.
  Future<String?> _ask(PlaybackPlace place, String name, MoveFrom from) async {
    if (place.isHere) {
      final target = ref.read(moveTargetProvider);
      final reply = name == MoveCommand.here
          ? await target.here(from)
          : await target.prepare(from);
      return reply.reason;
    }
    final result = await ref
        .read(commandSenderProvider)
        .send(place.id, name, arguments: from.toJson(), expires: _patience);
    return result.isDone
        ? null
        : result.reason ?? 'That device did not answer.';
  }

  void _drop(String place, MoveFrom from) {
    if (place == _here) return ref.read(moveTargetProvider).drop(from);
    unawaited(
      ref
          .read(commandSenderProvider)
          .send(place, MoveCommand.drop, arguments: from.toJson()),
    );
  }
}
