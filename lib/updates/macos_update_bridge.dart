import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:pub_semver/pub_semver.dart';

import 'models.dart';

final _log = Logger('sentorr.updates');

class MacOsUpdateBridge {
  static const _methods = MethodChannel('sentorr/sparkle_updater');
  static const _events = EventChannel('sentorr/sparkle_update_events');

  const MacOsUpdateBridge();

  Stream<Map<String, Object?>> get events => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => Map<String, Object?>.from(event as Map));

  Future<void> start({required bool automaticallyDownload}) =>
      _methods.invokeMethod<void>('start', {
        'automaticallyDownload': automaticallyDownload,
      });

  Future<void> check() => _methods.invokeMethod<void>('check');

  Future<void> download() => _methods.invokeMethod<void>('download');

  Future<void> cancelDownload() =>
      _methods.invokeMethod<void>('cancelDownload');

  Future<void> installAndRestart() =>
      _methods.invokeMethod<void>('installAndRestart');

  Future<void> setAutomaticallyDownload(bool enabled) => _methods
      .invokeMethod<void>('setAutomaticallyDownload', {'enabled': enabled});
}

/// [state] after a Sparkle event; Sparkle owns download and verification.
UpdateState applyMacUpdateEvent(
  UpdateState state,
  Map<String, Object?> event, {
  required String channel,
}) {
  final phase = UpdatePhase.values.firstWhere(
    (p) => p.name == event['phase'],
    orElse: () => UpdatePhase.idle,
  );
  final raw = event['version'] as String?;
  final version = raw == null ? null : _parse(raw);
  final error = event['error'] as String?;
  if (error != null) _log.warning('Sparkle update ${phase.name}: $error');
  return state.copyWith(
    phase: phase,
    release: version == null
        ? null
        : AppRelease(
            version: version,
            build: int.tryParse(event['build'].toString()) ?? 0,
            channel: channel,
            mandatory: false,
            notes: event['notes'] as String? ?? '',
            artifacts: const [],
          ),
    bytesReceived: (event['bytesReceived'] as num?)?.toInt() ?? 0,
    totalBytes: (event['totalBytes'] as num?)?.toInt() ?? 0,
    error: error,
    clearError: error == null,
    // Sparkle goes idle after a check that found nothing newer.
    upToDateAt: state.phase == UpdatePhase.checking && phase == UpdatePhase.idle
        ? DateTime.now()
        : null,
  );
}

Version? _parse(String version) {
  try {
    return Version.parse(version);
  } on FormatException {
    _log.warning('Sparkle reported an unreadable version: $version');
    return null;
  }
}
