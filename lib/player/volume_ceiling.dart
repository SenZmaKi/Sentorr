import 'dart:math';

/// How far another device's volume goes from here: its normal level. More
/// than that is turned up on purpose, in the player's settings, and may be
/// returned to until the volume is back to normal; a button held in a pocket
/// must not make a film twice as loud in another room.
class VolumeCeiling {
  static const normal = 100.0;

  double _highest = normal;

  /// The highest level to offer while the device is at [volume].
  double at(double volume) =>
      _highest = volume > normal ? max(_highest, volume) : normal;
}
