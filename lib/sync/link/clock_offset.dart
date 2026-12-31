/// How far another device's monotonic clock is ahead of this one's, from
/// ping round trips.
class ClockOffset {
  /// Clocks drift apart by milliseconds in this time, so an older sample is
  /// worth less than a slower new one.
  static const _window = Duration(minutes: 3);
  static const _drift = Duration(milliseconds: 20);

  final _samples = <_Sample>[];

  Duration? get value => _best?.offset;

  /// The shortest round trip leaves the least room for one way having been
  /// slower than the other.
  _Sample? get _best => _samples.isEmpty
      ? null
      : _samples.reduce((a, b) => b.roundTrip < a.roundTrip ? b : a);

  int get samples => _samples.length;

  /// A ping left at [sent] and its answer came at [received], both here;
  /// [there] is the other's clock as it answered.
  void add({
    required Duration sent,
    required Duration received,
    required Duration there,
  }) {
    final roundTrip = received - sent;
    if (roundTrip.isNegative) {
      throw const FormatException('Answered a ping not sent yet');
    }
    final sample = _Sample(
      at: received,
      roundTrip: roundTrip,
      offset: there - (sent + received) ~/ 2,
    );
    _samples.removeWhere((s) => received - s.at > _window);
    // An offset is off by half its round trip at most. Further apart than
    // that, a clock stopped: monotonic clocks do while a device sleeps.
    if (_best case final best?
        when (sample.offset - best.offset).abs() >
            (sample.roundTrip + best.roundTrip) ~/ 2 + _drift) {
      _samples.clear();
    }
    _samples.add(sample);
  }
}

class _Sample {
  const _Sample({
    required this.at,
    required this.roundTrip,
    required this.offset,
  });
  final Duration at, roundTrip, offset;
}
