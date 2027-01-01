import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../player/session.dart';
import 'service.dart';

final _log = Logger('sentorr.sync.awake');

/// Keeps this device from sleeping while another plays or copies a video from
/// it, as it would while playing that itself. Bootstrap starts it.
final stayAwakeProvider = Provider<StayAwake>((ref) {
  final awake = StayAwake(
    ref.read(syncServiceProvider).server.reading,
    playsHere: () => ref.read(playerSessionProvider) != null,
    set: (on) => WakelockPlus.toggle(enable: on),
  );
  ref.onDispose(awake.dispose);
  return awake;
});

class StayAwake {
  StayAwake(this._reading, {required this.playsHere, required this.set}) {
    _reading.addListener(_changed);
    _changed();
  }

  /// A player asks for several parts of a file with pauses in between.
  static const _rest = Duration(seconds: 30);

  /// The video view here lets the screen sleep as it closes, whoever else
  /// needs it awake, so it is asked for again.
  static const _again = Duration(seconds: 15);

  final ValueListenable<int> _reading;
  final bool Function() playsHere;
  final Future<void> Function(bool on) set;
  Timer? _repeat, _release;

  void _changed() {
    if (_reading.value > 0) {
      _release?.cancel();
      _release = null;
      if (_repeat != null) return;
      _log.info('Staying awake: another device reads a video from here');
      _repeat = Timer.periodic(_again, (_) => _set(true));
      _set(true);
    } else if (_repeat != null) {
      _release ??= Timer(_rest, _let);
    }
  }

  void _let() {
    _repeat?.cancel();
    _repeat = _release = null;
    _log.info('Free to sleep: no other device reads from here');
    // The player's own view keeps it awake then.
    if (!playsHere()) _set(false);
  }

  void _set(bool on) => set(on).catchError(
    (Object error) => _log.info('Could not keep the device awake: $error'),
  );

  void dispose() {
    _reading.removeListener(_changed);
    _release?.cancel();
    if (_repeat == null) return;
    _repeat!.cancel();
    _set(false);
  }
}
