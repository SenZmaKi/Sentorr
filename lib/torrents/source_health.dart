import 'dart:async';

import 'package:logging/logging.dart';

import 'models.dart';
import 'sources/source.dart';

final _log = Logger('sentorr.torrents');

/// Remembers sources that stopped answering, so a site being down slows at
/// most one search rather than each of them.
class SourceHealth {
  SourceHealth({this.now = DateTime.now});
  final DateTime Function() now;
  static const restFor = Duration(minutes: 2);
  final _resting = <TorrentSourceId, DateTime>{};

  bool resting(TorrentSourceId id) {
    final until = _resting[id];
    return until != null && now().isBefore(until);
  }

  void answered(TorrentSourceId id) => _resting.remove(id);

  void unresponsive(TorrentSourceId id) {
    _log.info('Skipping ${id.name} for ${restFor.inMinutes}m: not responding');
    _resting[id] = now().add(restFor);
  }
}

/// Decides when one search stops waiting for sources whose site is not
/// replying. Only a request left hanging counts: a source still working
/// through several quick requests is never cut off.
class SearchPatience {
  SearchPatience({
    this.withResults = const Duration(seconds: 3),
    this.withoutResults = const Duration(seconds: 5),
    this.unanswered = const Duration(seconds: 15),
  });

  /// How long a request may hang once another source found something, once
  /// the others all came back empty, and while none has answered at all.
  final Duration withResults, withoutResults, unanswered;

  static const _interval = Duration(milliseconds: 250);
  final _clock = Stopwatch()..start();
  final _pending = <SourceActivity, Completer<void>>{};
  Duration? _answered;
  bool _found = false;
  Timer? _timer;

  /// Completes if [activity]'s source should be given up on.
  Future<void> exhausted(SourceActivity activity) {
    activity.onRequest = () =>
        _timer ??= Timer.periodic(_interval, (_) => _check());
    return (_pending[activity] = Completer<void>()).future;
  }

  /// [activity]'s source finished; [releases] is null when it failed.
  void finished(SourceActivity activity, int? releases) {
    _pending.remove(activity);
    activity.onRequest = null;
    if (releases != null) _answered ??= _clock.elapsed;
    if ((releases ?? 0) > 0) _found = true;
    if (_pending.isEmpty) close();
  }

  void _check() {
    final answered = _answered;
    final waiting = _pending.entries.toList();
    final onlyHung = waiting.every((e) => e.key.waiting.isRunning);
    for (final MapEntry(key: activity, value: done) in waiting) {
      final hung = activity.waiting.elapsed;
      final bool spent;
      if (answered == null) {
        spent = hung >= unanswered;
      } else {
        // On a slow connection every site is slow: allow at least as long
        // again as the first answer took.
        final base = _found ? withResults : withoutResults;
        final grace = answered > base ? answered : base;
        spent =
            (_found || onlyHung) &&
            hung >= grace &&
            _clock.elapsed - answered >= grace;
      }
      if (spent && !done.isCompleted) done.complete();
    }
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    for (final activity in _pending.keys) {
      activity.onRequest = null;
    }
  }
}
