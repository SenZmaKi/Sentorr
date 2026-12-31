/// Playback speeds, counted in hundredths so repeated steps never drift.
abstract final class PlaybackSpeed {
  static const presets = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const _min = 25, _max = 200, _step = 5;

  static int _hundredths(double speed) => (speed * 100).round();

  static bool same(double a, double b) => _hundredths(a) == _hundredths(b);

  static bool isPreset(double speed) => presets.any((p) => same(p, speed));

  /// One fine step from [speed]; null at the end of the range.
  static double? step(double speed, int direction) {
    final from = _hundredths(speed);
    final next = (from + direction * _step).clamp(_min, _max);
    return next == from ? null : next / 100;
  }

  /// The nearest preset past [speed] that way, or the last one there is.
  static double preset(double speed, int direction) {
    final from = _hundredths(speed);
    return direction > 0
        ? presets.firstWhere(
            (p) => _hundredths(p) > from,
            orElse: () => presets.last,
          )
        : presets.lastWhere(
            (p) => _hundredths(p) < from,
            orElse: () => presets.first,
          );
  }

  /// Without needless zeros, e.g. `1.5×`.
  static String label(double speed) =>
      '${(_hundredths(speed) / 100).toString().replaceFirst(RegExp(r'\.0$'), '')}×';

  /// As wide at every speed, e.g. `1.50×`.
  static String amount(double speed) =>
      '${(_hundredths(speed) / 100).toStringAsFixed(2)}×';
}
