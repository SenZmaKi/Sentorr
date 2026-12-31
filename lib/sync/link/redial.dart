import 'dart:async';
import 'dart:math';

import 'package:logging/logging.dart';

import '../models.dart';
import 'dial.dart';
import 'link.dart';

final _log = Logger('sentorr.sync.link');

/// Dials one paired device until there is a link with it.
class Redialer {
  Redialer({
    required this.name,
    required this.addresses,
    required this.linked,
    required this.dial,
    required this.settle,
  });

  static const _first = Duration(milliseconds: 500);
  static const _longest = Duration(minutes: 1);

  /// A link that lasted this long was a working one.
  static const _lasting = Duration(seconds: 10);

  final String Function() name;

  /// Where it might be, likeliest first. Empty waits for a sighting.
  final List<DeviceAddress> Function() addresses;
  final bool Function() linked;
  final LinkDial Function(DeviceAddress to) dial;

  /// Takes a dialled connection to a [PeerLink] or closes it; throws when it
  /// was refused.
  final Future<void> Function(LinkDial dial) settle;

  Timer? _timer;
  LinkDial? _dialling;
  int _failures = 0, _dials = 0;
  String? _problem;
  bool _stopped = false;

  /// Dials at once, backoff forgotten. One already dialling the likeliest
  /// address is left to finish unless [restart], e.g. on another network.
  void now({bool restart = false}) {
    if (_stopped || linked()) return;
    _failures = _dials = 0;
    if (_dialling case final dialling?) {
      if (!restart && dialling.to == addresses().firstOrNull) return;
      _dialling = null;
      dialling.abort();
    }
    _schedule(Duration.zero);
  }

  void connected() {
    _timer?.cancel();
    _problem = null;
    // Should it drop at once, neither a minute's wait nor a tight loop.
    _failures = min(_failures, 3);
  }

  void lost({required Duration after}) {
    if (after > _lasting) _failures = 0;
    _schedule(_wait);
    _failures++;
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _dialling?.abort();
    _dialling = null;
  }

  Duration get _wait {
    if (_failures == 0) return Duration.zero;
    final wait = _first * (1 << min(_failures - 1, 10));
    return wait < _longest ? wait : _longest;
  }

  void _schedule(Duration wait) {
    if (_stopped) return;
    _timer?.cancel();
    _timer = Timer(wait, () => unawaited(_dial()));
  }

  Future<void> _dial() async {
    if (_stopped || linked() || _dialling != null) return;
    final known = addresses();
    if (known.isEmpty) return;
    final to = known[_dials++ % known.length];
    LinkDial? dialling;
    try {
      dialling = _dialling = dial(to);
      await settle(dialling);
    } catch (error) {
      if (_dialling == dialling && !linked()) _report(to, dialProblem(error));
    }
    // Restarted or stopped meanwhile.
    if (_dialling != dialling) return;
    _dialling = null;
    if (linked()) return;
    _failures++;
    _schedule(_wait);
  }

  /// Once per reason: a device that is off is dialled for as long as it is.
  void _report(DeviceAddress to, String problem) {
    final level = problem == _problem ? Level.FINE : Level.INFO;
    _problem = problem;
    _log.log(
      level,
      'No link with ${name()} at ${to.host}:${to.port}: $problem',
    );
  }
}
