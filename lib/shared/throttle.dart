import 'dart:async';

/// Runs [_run] on the first call, then at most once per [interval], and
/// always once more after the last call.
class Throttle {
  Throttle(this.interval, this._run);

  final Duration interval;

  /// Whether it did anything; if not, the next call need not wait.
  final bool Function() _run;
  Timer? _wait;
  bool _again = false;

  void call() {
    if (_wait != null) {
      _again = true;
    } else {
      _fire();
    }
  }

  void _fire() {
    _again = false;
    if (!_run()) return;
    _wait = Timer(interval, () {
      _wait = null;
      if (_again) _fire();
    });
  }

  void cancel() {
    _wait?.cancel();
    _wait = null;
    _again = false;
  }
}
