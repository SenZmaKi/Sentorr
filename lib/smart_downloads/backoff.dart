/// Picks whose download could not start or failed wait before they are
/// tried again, longer after each failure, rather than for the rest of the
/// session: a source that was down may be back on a later run.
class PickBackoff {
  PickBackoff({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;

  /// The first wait: one smart downloads interval.
  static const first = Duration(minutes: 30);
  static const longest = Duration(hours: 12);

  final _failures = <String, ({int count, DateTime retryAt})>{};

  /// Whether [id] failed lately and is still waiting to be tried again.
  bool waiting(String id) {
    final failure = _failures[id];
    return failure != null && _now().isBefore(failure.retryAt);
  }

  /// Records that [id] failed; returns how long until it may be retried.
  Duration failed(String id) {
    final count = (_failures[id]?.count ?? 0) + 1;
    final wait = _wait(count);
    _failures[id] = (count: count, retryAt: _now().add(wait));
    return wait;
  }

  /// Forgets [id]'s failures, e.g. once it downloads.
  void succeeded(String id) => _failures.remove(id);

  static Duration _wait(int failures) {
    final doubled = first * (1 << (failures - 1).clamp(0, 10));
    return doubled > longest ? longest : doubled;
  }
}
