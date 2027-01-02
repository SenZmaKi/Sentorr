import '../session/session_host.dart';

/// What devices ask of each other to move playback. The one it moves to does
/// the work and pulls from where it plays, whoever asked for it.
abstract final class MoveCommand {
  /// To where playback may go, with [MoveFrom]: open it, held and silent.
  static const prepare = 'move.prepare';

  /// With [MoveFrom]: play it there. Answers once it plays, or with why not.
  static const here = 'move.here';

  /// With [MoveFrom]: it will not move there after all.
  static const drop = 'move.drop';

  /// To where it plays: answers with a `MoveOffer`.
  static const offer = 'move.offer';

  /// To where it plays: stop once at `atMs` and answer with the exact
  /// `positionMs`, the `epoch` to play it under and whether it was `playing`.
  /// `item` is what plays.
  static const commit = 'move.commit';

  /// To where it played: it could not start, so play on.
  static const failed = 'move.failed';

  /// Start something new there; see `PlayOnRequest`.
  static const play = 'move.play';
}

/// The session to move, and the device that plays it.
class MoveFrom {
  const MoveFrom(this.device, this.session);

  final String device;
  final SessionKey session;

  Map<String, dynamic> toJson() => {
    'device': device,
    'session': session.id,
    'epoch': session.epoch,
  };

  static MoveFrom fromJson(Map<String, dynamic> json) => switch (json) {
    {
      'device': final String device,
      'session': final String id,
      'epoch': final int epoch,
    } =>
      MoveFrom(device, (id: id, epoch: epoch)),
    _ => throw const FormatException('Nothing to move'),
  };

  @override
  bool operator ==(Object other) =>
      other is MoveFrom && other.device == device && other.session == session;

  @override
  int get hashCode => Object.hash(device, session);
}

/// Why playback could not move, in words for the viewer.
class MoveProblem implements Exception {
  const MoveProblem(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

/// How long the parts of a move may take.
abstract final class MoveTiming {
  /// After where it played stopped, it may start elsewhere only this long.
  static const start = Duration(seconds: 3);

  /// Where it played goes on by itself after this. Longer than [start], as
  /// the two are not measured from quite the same moment.
  static const resume = Duration(seconds: 5);

  /// A link that comes back sooner settles which device goes on. Later, the
  /// viewer has moved on, and only Play starts anything.
  static const settle = Duration(seconds: 30);

  /// The furthest ahead playback goes on to meet the held picture.
  static const furthest = Duration(seconds: 4);
}
