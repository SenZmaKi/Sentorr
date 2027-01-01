import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/session.dart';
import '../../player/stream/offline_source.dart';
import '../../player/warm/provider.dart';
import '../../player/warm/warm_playback.dart';
import '../commands/receiver.dart';
import '../commands/sender.dart';
import '../link/link.dart';
import '../session/session_host.dart';
import 'commands.dart';
import 'landing.dart';
import 'offer.dart';
import 'play_on_request.dart';
import 'target_media.dart';
import 'target_room.dart';

final _log = Logger('sentorr.sync.move');

/// Read before `linkLayerProvider`, so commands find their handlers.
final moveTargetProvider = Provider<MoveTarget>((ref) {
  final target = MoveTarget(ref);
  final receiver = ref.read(commandReceiverProvider);
  final stops = [
    receiver.handle(
      MoveCommand.prepare,
      (c) => target.prepare(MoveFrom.fromJson(c.arguments)),
    ),
    receiver.handle(
      MoveCommand.here,
      (c) => target.here(MoveFrom.fromJson(c.arguments)),
    ),
    receiver.handle(MoveCommand.drop, (c) {
      target.drop(MoveFrom.fromJson(c.arguments));
      return const CommandReply.done();
    }),
    receiver.handle(
      MoveCommand.play,
      (c) => startHere(ref, PlayOnRequest.fromJson(c.arguments)),
    ),
  ];
  ref.onDispose(() {
    for (final stop in stops) {
      stop();
    }
  });
  return target;
});

/// Brings playback to this device from another one: opens it here unseen,
/// asks the other to stop where it is held, and plays from there.
class MoveTarget {
  MoveTarget(this._ref);

  final Ref _ref;

  /// Newer than any before, so an older one stops at its next step.
  int _attempt = 0;
  MoveFrom? _from;

  /// The other device has been asked to stop, which nothing may interrupt.
  bool _taking = false;

  /// How far ahead of playback to hold the picture: about as long as moving
  /// it there takes on this device.
  Duration _lead = const Duration(milliseconds: 700);
  static const _shortest = Duration(milliseconds: 400);
  static const _longest = Duration(milliseconds: 2500);

  WarmPlayback get _warm => _ref.read(warmPlaybackProvider);
  LinkHub get _hub => _ref.read(linkHubProvider);

  /// Opens what plays there without showing it, in case it moves here.
  Future<CommandReply> prepare(MoveFrom from) async {
    if (_taking) return const CommandReply.refused('Playback is moving there.');
    final attempt = _begin(from);
    try {
      if (_ref.read(playerSessionProvider) != null) {
        throw const MoveProblem('Something else plays there.');
      }
      if (outOfSight(_ref)) throw const MoveProblem(notOpen);
      final offer = await _ask(from, attempt);
      final source = _ref.read(moveMediaProvider)(offer, from.device);
      await _hold(offer, source, _now(from, offer), attempt);
      return const CommandReply.done();
    } on MoveProblem catch (problem) {
      _log.info('Not prepared for a move from ${from.device}: $problem');
      return CommandReply.refused(problem.reason);
    }
  }

  /// Lets go of what was prepared for [from], or gives up on it.
  void drop(MoveFrom from) {
    if (_from?.session.id != from.session.id) return;
    if (_taking) {
      _log.info('Too late to call off the move from ${from.device}');
      return;
    }
    _attempt++;
    _from = null;
    unawaited(_warm.drop('playback stays where it is'));
  }

  /// Plays what [from] names here, once that device has stopped.
  Future<CommandReply> here(MoveFrom from) async {
    if (_ref.read(sessionHostProvider).current?.id == from.session.id) {
      return const CommandReply.done();
    }
    if (_taking) return const CommandReply.refused('Playback is moving there.');
    final clock = Stopwatch()..start();
    final attempt = _begin(from);
    Displaced? displaced;
    try {
      if (outOfSight(_ref)) throw const MoveProblem(notOpen);
      final offer = await _ask(from, attempt);
      final source = _ref.read(moveMediaProvider)(offer, from.device);
      if (_ref.read(playerSessionProvider) != null) {
        await checkReady(source);
        _check(attempt);
        displaced = await makeRoom(_ref);
        _check(attempt);
      }
      final held = await _aim(from, offer, source, attempt);
      _log.info('Ready at $held after ${clock.elapsedMilliseconds} ms');
      _taking = true;
      try {
        await _take(from, offer, source, held);
      } finally {
        _taking = false;
      }
      _log.info('Playing here ${clock.elapsedMilliseconds} ms after asked');
      return const CommandReply.done();
    } on Object catch (error, stack) {
      final reason = error is MoveProblem
          ? error.reason
          : 'That did not work on that device.';
      if (error is MoveProblem) {
        _log.info('Playback did not move here: $reason');
      } else {
        _log.warning('Playback did not move here', error, stack);
      }
      if (attempt == _attempt) unawaited(_warm.drop(reason));
      displaced?.restore(_ref);
      return CommandReply.failed(reason);
    }
  }

  int _begin(MoveFrom from) {
    _from = from;
    return ++_attempt;
  }

  void _check(int attempt) {
    if (attempt != _attempt) throw const MoveProblem('It was called off.');
  }

  Future<CommandResult> _send(
    MoveFrom from,
    String name, [
    Map<String, dynamic> arguments = const {},
    Duration expires = CommandSender.defaultExpiry,
  ]) => _ref
      .read(commandSenderProvider)
      .send(
        from.device,
        name,
        arguments: {'session': from.session.id, ...arguments},
        epoch: from.session.epoch,
        expires: expires,
      );

  Future<MoveOffer> _ask(MoveFrom from, int attempt) async {
    final result = await _send(from, MoveCommand.offer);
    _check(attempt);
    if (!result.isDone) {
      throw MoveProblem(result.reason ?? 'That device did not answer.');
    }
    return MoveOffer.fromJson(result.data) ??
        (throw const MoveProblem('That device sent something unreadable.'));
  }

  /// Where playback is there now, as well as the clocks agree.
  Duration _now(MoveFrom from, MoveOffer offer) {
    final offset = _hub.links[from.device]?.clockOffset;
    final position = offset == null
        ? offer.anchor.position
        : offer.anchor.positionAt(_hub.now + offset);
    return position > offer.duration ? offer.duration : position;
  }

  Future<Duration> _hold(
    MoveOffer offer,
    OfflineSource source,
    Duration position,
    int attempt,
  ) async {
    final held = await _warm.warm(offer.request(source, position));
    _check(attempt);
    final state = _warm.state.value;
    if (!held || state?.position == null) {
      throw MoveProblem(state?.problem ?? 'The video did not open there.');
    }
    return state!.position!;
  }

  /// Holds the picture a little ahead of playback, which goes on until it is
  /// there: starting where the picture is held takes a tenth of the time of
  /// seeking to where the other device stopped.
  Future<Duration> _aim(
    MoveFrom from,
    MoveOffer offer,
    OfflineSource source,
    int attempt,
  ) async {
    final rate = offer.anchor.rate;
    if (rate == 0) return _hold(offer, source, offer.anchor.position, attempt);
    final state = _warm.state.value;
    final open =
        state?.stage == WarmStage.ready &&
        state!.request.covers(offer.request(source, Duration.zero));
    if (open) {
      final ahead = state.position! - _now(from, offer);
      if (ahead >= Duration.zero && ahead <= _longest * rate) {
        return state.position!;
      }
    }
    // Opening takes as long as it takes; only then is it known how far ahead
    // to go.
    if (!open) await _hold(offer, source, _now(from, offer), attempt);
    var lead = _lead;
    for (var tries = 1; ; tries++) {
      final clock = Stopwatch()..start();
      final started = _hub.now;
      final target = _now(from, offer) + lead * rate;
      final held = await _hold(
        offer,
        source,
        // The end itself has no picture to hold.
        _min(target, offer.duration - const Duration(seconds: 1)),
        attempt,
      );
      final took = _hub.now - started > clock.elapsed
          ? _hub.now - started
          : clock.elapsed;
      final next = took * 1.25;
      _lead = next < _shortest
          ? _shortest
          : next > _longest
          ? _longest
          : next;
      if (near(held, _now(from, offer)) || held > _now(from, offer)) {
        return held;
      }
      if (tries == 3) {
        _log.info('Playback is past what is held; it starts with a seek');
        return held;
      }
      lead = _lead;
    }
  }

  /// Has the other device stop, and starts here at once.
  Future<void> _take(
    MoveFrom from,
    MoveOffer offer,
    OfflineSource source,
    Duration held,
  ) async {
    final rate = offer.anchor.rate;
    final ahead = held - _now(from, offer);
    final wait = rate == 0 || ahead < Duration.zero
        ? Duration.zero
        : ahead * (1 / rate);
    // From before it can have stopped, as only its own clock knows when.
    final deadline = _hub.now + wait + MoveTiming.start;
    final result = await _send(from, MoveCommand.commit, {
      'item': offer.item.id,
      'atMs': held.inMilliseconds,
    }, wait + MoveTiming.start);
    if (result.status == CommandStatus.refused) {
      throw MoveProblem(result.reason!);
    }
    try {
      if (result.data
          case {'positionMs': final int position, 'epoch': final int epoch}
          when result.isDone) {
        final at = Duration(milliseconds: position);
        _log.info('Taking over at $at, $held held');
        await land(
          _ref,
          offer: offer,
          source: source,
          session: (id: from.session.id, epoch: epoch),
          at: at,
          // A paused film stays paused wherever it goes.
          playing: result.data['playing'] != false,
          deadline: deadline,
        );
      } else {
        throw MoveProblem(result.reason ?? 'That device did not answer.');
      }
    } on Object {
      // It may have stopped, so it is told to go on rather than left to find
      // out.
      unawaited(_send(from, MoveCommand.failed));
      rethrow;
    }
  }
}

Duration _min(Duration a, Duration b) => a < b ? a : b;
