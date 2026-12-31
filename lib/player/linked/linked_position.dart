import 'dart:async';

import 'package:flutter/foundation.dart';

import '../listenable_views.dart';

/// A position worked out when asked for. It tells of time passing only while
/// someone listens and it moves, so nothing runs otherwise.
class LinkedPosition extends WhileListened
    implements ValueListenable<Duration> {
  LinkedPosition(this._read, {required this._moves});

  /// As often as a clock and a seek bar need to look smooth.
  static const step = Duration(milliseconds: 200);

  final Duration Function() _read;
  final bool Function() _moves;
  Timer? _timer;
  bool _listened = false;

  @override
  Duration get value => _read();

  @override
  void started() {
    _listened = true;
    _sync();
  }

  @override
  void stopped() {
    _listened = false;
    _sync();
  }

  /// Where it is or whether it moves may have changed.
  void changed() {
    _sync();
    notifyListeners();
  }

  void _sync() {
    if (_listened && _moves()) {
      _timer ??= Timer.periodic(step, (_) => notifyListeners());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
}
