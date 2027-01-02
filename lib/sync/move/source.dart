import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/linked/linked_player.dart';
import '../../player/playback_controls.dart';
import '../../player/queue_builder.dart';
import '../../player/session.dart';
import '../../shared/errors/error_reports.dart';
import '../commands/receiver.dart';
import '../devices.dart';
import '../link/link.dart';
import '../live/peer_topics.dart';
import '../session/session_host.dart';
import '../session/session_topic.dart';
import '../session/shared_session.dart';
import 'commands.dart';
import 'offer_reader.dart';

final _log = Logger('sentorr.sync.move');

/// Read before `linkLayerProvider`, so commands find their handlers.
final moveSourceProvider = Provider<MoveSource>((ref) {
  final source = MoveSource(ref);
  final receiver = ref.read(commandReceiverProvider);
  final stops = [
    receiver.handle(MoveCommand.offer, source._offer),
    receiver.handle(MoveCommand.commit, source._commit),
    receiver.handle(MoveCommand.failed, source._failed),
  ];
  // Through the container, since nothing watches this provider. A moment
  // later, so the session host has heard the same.
  final topics = ref.container.listen(
    peerTopicsProvider,
    (_, _) => scheduleMicrotask(() {
      if (ref.mounted) source._heard();
    }),
  );
  ref.onDispose(() {
    topics.close();
    for (final stop in stops) {
      stop();
    }
    source._claim?.end();
  });
  return source;
});

/// Lets playback here go to another device: tells it all it needs, stops when
/// it is ready, and goes on by itself if it never starts there. Until it asks
/// to stop, playback here is left alone.
class MoveSource {
  MoveSource(this._ref);

  final Ref _ref;
  _Claim? _claim;

  SessionHost get _host => _ref.read(sessionHostProvider);
  LinkHub get _hub => _ref.read(linkHubProvider);

  /// The player [command] is about, or why it is not here to move.
  (PlaybackControls?, String) _player(ReceivedCommand command) {
    final controls = _host.controls, current = _host.current;
    if (controls == null) return (null, 'Nothing is playing there now.');
    if (current == null ||
        command.arguments['session'] != current.id ||
        command.epoch != current.epoch) {
      return (null, 'Playback has changed. Try again.');
    }
    final taker = _claim;
    if (taker != null && !taker.lost && taker.by != command.deviceId) {
      return (null, 'It is already moving to another device.');
    }
    return (controls, '');
  }

  Future<CommandReply> _offer(ReceivedCommand command) async {
    final (controls, refusal) = _player(command);
    if (controls == null) return CommandReply.refused(refusal);
    try {
      final offer = await _ref.read(offerReaderProvider).offer(controls);
      return CommandReply.done(offer.toJson());
    } on MoveProblem catch (problem) {
      return CommandReply.refused(problem.reason);
    }
  }

  /// Asked again under the same id, the receiver repeats the first answer.
  Future<CommandReply> _commit(ReceivedCommand command) async {
    final (controls, refusal) = _player(command);
    if (controls == null) return CommandReply.refused(refusal);
    const changed = CommandReply.refused('Playback has changed. Try again.');
    final item = command.arguments['item'], at = command.arguments['atMs'];
    if (controls.session.value?.current?.id != item || at is! int) {
      return changed;
    }
    _claim?.end();
    final claim = _claim = _Claim(
      command.deviceId,
      _host.current!,
      controls.session.value!.request,
    );
    await _reach(controls, Duration(milliseconds: at));
    if (!identical(_claim, claim) ||
        command.isExpired ||
        _host.current != claim.session ||
        controls.session.value?.current?.id != item) {
      if (identical(_claim, claim)) _claim = null;
      return command.isExpired ? const CommandReply.expired() : changed;
    }
    claim.wanted = controls.playing.value;
    final Duration position;
    try {
      await controls.pause();
      position = await _ref.read(offerReaderProvider).position(controls);
    } on Object catch (error, stack) {
      _log.warning('Could not stop for a move', error, stack);
      _resume(claim, 'it could not stop here');
      return const CommandReply.failed('That device could not stop it.');
    }
    _log.info('Stopped at $position for ${claim.by} to go on');
    _await(claim);
    claim.watchPlay(controls, () => _takeBack(claim));
    return CommandReply.done({
      'positionMs': position.inMilliseconds,
      'epoch': claim.session.epoch + 1,
      'playing': claim.wanted,
    });
  }

  /// Gives the other device a moment to be heard playing.
  void _await(_Claim claim) {
    claim
      ..overdue = false
      ..lost = false
      ..timer = Timer(MoveTiming.resume, () {
        claim.overdue = true;
        _heard();
      });
    _watchLink(claim);
  }

  /// Plays on until [at], where the other device holds its picture, unless
  /// that is not soon.
  Future<void> _reach(PlaybackControls controls, Duration at) async {
    final ahead = at - controls.position.value;
    final speed = controls.speed.value;
    if (!controls.running.value ||
        ahead <= Duration.zero ||
        ahead > MoveTiming.furthest * speed) {
      return;
    }
    final there = Completer<void>();
    void check() {
      if (!there.isCompleted &&
          (controls.position.value >= at || !controls.running.value)) {
        there.complete();
      }
    }

    final values = Listenable.merge([
      controls.position,
      controls.running,
      controls.session,
    ])..addListener(check);
    try {
      await there.future.timeout(
        ahead * (1 / speed) + const Duration(milliseconds: 500),
        onTimeout: () {},
      );
    } finally {
      values.removeListener(check);
    }
  }

  CommandReply _failed(ReceivedCommand command) {
    final claim = _claim;
    if (claim != null &&
        claim.by == command.deviceId &&
        claim.session.id == command.arguments['session']) {
      _resume(claim, 'it could not start there');
    }
    return const CommandReply.done();
  }

  /// Goes on here as before the move.
  void _resume(_Claim claim, String reason) {
    if (!identical(_claim, claim)) return;
    _log.info('Playing on here: $reason');
    final controls = _reclaim(claim);
    if (controls != null && claim.wanted) {
      controls.play().catchError(
        (Object error, StackTrace stack) =>
            _log.warning('Could not play on after a move', error, stack),
      );
    }
  }

  /// The viewer pressed Play here before it started there.
  void _takeBack(_Claim claim) {
    if (!identical(_claim, claim)) return;
    _log.info('Played on here before it started on ${claim.by}');
    _reclaim(claim);
  }

  /// Makes this device the one that has the session, also over one that
  /// starts late. Null when something else is open by now.
  PlaybackControls? _reclaim(_Claim claim) {
    claim.end();
    _claim = null;
    final controls = _host.controls;
    if (controls == null ||
        !identical(controls.session.value?.request, claim.request)) {
      return null;
    }
    _host.openAs(
      claim.request,
      id: claim.session.id,
      epoch: claim.session.epoch + 2,
    );
    return controls;
  }

  /// Out of touch, the other device may well play: a pause is better than
  /// sound from two rooms. Back soon, it says whether it does.
  void _watchLink(_Claim claim) {
    final link = _hub.links[claim.by];
    void lost() {
      if (!identical(_claim, claim)) return;
      if (_hub.links[claim.by]?.isOpen ?? false) return _watchLink(claim);
      claim
        ..lost = true
        ..timer?.cancel();
      final name =
          _ref.read(devicesProvider).byId(claim.by)?.name ?? 'That device';
      _log.info('Staying paused: the link to $name was lost as it took over');
      ErrorReports.report(
        '$name is out of reach',
        const MoveProblem('Playback is paused. Press Play to go on here.'),
      );
      final since = _hub.now;
      claim.back = _hub.opened.listen((link) {
        if (link.deviceId != claim.by || !identical(_claim, claim)) return;
        claim.back?.cancel().ignore();
        if (_hub.now - since > MoveTiming.settle) return;
        _log.info('$name is back; checking whether it has playback');
        _await(claim);
      });
    }

    if (link == null || !link.isOpen) return lost();
    unawaited(link.closed.then((_) => lost()));
  }

  void _heard() {
    final mine = _host.claim;
    if (mine == null) return;
    for (final MapEntry(key: device, value: topics)
        in _ref.read(peerTopicsProvider).entries) {
      final session = topics[sessionTopic.name];
      if (session == null ||
          session['id'] != mine.id ||
          session['epoch'] is! int ||
          (session['epoch'] as int) <= mine.epoch) {
        continue;
      }
      // Still loading there, it could yet fail and go on here.
      final started = switch (_named(session['status'])) {
        SessionStatus.playing || SessionStatus.ended => true,
        // For a moment as it opens too.
        SessionStatus.paused =>
          _claim == null || !_claim!.wanted || _claim!.lost || _claim!.overdue,
        _ => false,
      };
      if (started && _host.movedAway) _handOver(device);
      return;
    }
    if (_claim case final claim? when claim.overdue && !claim.lost) {
      _resume(claim, 'it does not have playback');
    }
  }

  SessionStatus? _named(Object? name) =>
      SessionStatus.values.where((s) => s.name == name).firstOrNull;

  /// The player here becomes the remote for [device], in one step.
  void _handOver(String device) {
    if (!_ref
        .read(linkedPlayerProvider.notifier)
        .open(device, handedOver: true)) {
      return;
    }
    _log.info('Playback is on $device now');
    _claim?.end();
    _claim = null;
    _host.controls?.local?.engine.silence().ignore();
    _ref.read(playerSessionProvider.notifier).close();
  }
}

/// One device's hold on the session, from when it asks this one to stop.
class _Claim {
  _Claim(this.by, this.session, this.request);

  final String by;
  final SessionKey session;
  final PlayRequest request;
  bool wanted = true;

  /// It should have started by now.
  bool overdue = false;

  /// The link went before it was heard to play, so another may take it.
  bool lost = false;
  Timer? timer;
  StreamSubscription<PeerLink>? back;
  VoidCallback? _unwatch;

  void watchPlay(PlaybackControls controls, VoidCallback onPlay) {
    void check() {
      if (controls.playing.value) onPlay();
    }

    controls.playing.addListener(check);
    _unwatch = () => controls.playing.removeListener(check);
  }

  void end() {
    timer?.cancel();
    back?.cancel().ignore();
    _unwatch?.call();
    _unwatch = null;
  }
}
