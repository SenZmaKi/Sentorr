import 'dart:math';

/// Which session the open player is, and whether it still has it.
class SessionClaim {
  SessionClaim(this.id, this.epoch);
  SessionClaim.fresh() : this(_newId(), 1);

  final String id;
  final int epoch;
  bool stoodDown = false;

  /// The pause for it has gone through.
  bool paused = false;

  static final _random = Random.secure();
  static String _newId() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
