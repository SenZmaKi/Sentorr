import 'dart:async';
import 'dart:io';

/// What run.py asks of a process.
class LabOptions {
  LabOptions.read()
    : role = _env['SENTORR_LAB_ROLE']!,
      root = Directory(_env['SENTORR_LAB_ROOT']!),
      media = File(_env['SENTORR_LAB_MEDIA']!),
      shown = _env['SENTORR_LAB_SHOWN'] == '1',
      partial = _env['SENTORR_LAB_PARTIAL'] == '1',
      cold = _env['SENTORR_LAB_COLD'] == '1',
      late = _env['SENTORR_LAB_LATE'] == '1',
      sidecar = _env['SENTORR_LAB_SIDECAR'] == '1',
      outage = _env['SENTORR_LAB_OUTAGE'] ?? '',
      rounds = int.parse(_env['SENTORR_LAB_ROUNDS'] ?? '1');

  static final _env = Platform.environment;

  final String role;
  final Directory root;
  final File media;

  /// Whether to show both windows for a person to try, rather than measure.
  final bool shown;
  final bool partial, cold, sidecar;

  /// The phone has let go of its torrent by the time playback comes back.
  final bool late;
  final String outage;
  final int rounds;
}

Future<void> waitFor(
  String what,
  bool Function() ready, {
  Duration limit = const Duration(seconds: 60),
}) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > limit) throw TimeoutException('Never came: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
