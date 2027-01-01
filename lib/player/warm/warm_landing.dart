import 'dart:async';

import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../engine.dart';
import '../session.dart';
import '../stream/stream_status.dart';
import 'warm_playback.dart';
import 'warm_request.dart';

final _log = Logger('sentorr.player.warm');

/// Starts [engine], prepared for [request], as [session] wants it: from its
/// position, with this device's own sound as it is set now. Playback waits
/// until it is there, so nothing sounds from where it was held.
Future<void> land(
  PlaybackEngine engine,
  WarmRequest request,
  PlayerSession session,
) async {
  final seeks = engine.seekGeneration;
  if (!session.pinSource) engine.streaming.allowPeerRecovery();
  // Whoever takes the engine attaches history and the rest first.
  await Future<void>.value();
  bool current() => engine.streaming.item?.id == request.item.id;
  try {
    engine.followSettings();
    engine.streaming.updateBuffers().ignore();
    if (request.hasChoices) engine.savePreferences?.call(request.applyTo);
    await _opened(engine, current);
    final start = session.starts[request.item.id];
    // The viewer may have moved on from there already.
    if (start != null &&
        current() &&
        engine.seekGeneration == seeks &&
        !near(engine.state.position, start)) {
      await engine.seek(start);
    }
  } on Object catch (error, stack) {
    _log.warning('Could not start from the new position', error, stack);
  } finally {
    await engine.intent.settled();
  }
  await _restoreSeeking(engine, current);
}

/// A position can be set only once the file is open. A failure ends the wait
/// too; the player page shows it as any other.
Future<void> _opened(PlaybackEngine engine, bool Function() current) async {
  bool opening() => const {
    StreamStage.preparing,
    StreamStage.streaming,
  }.contains(engine.streaming.status.value?.stage);
  while (current() && opening() && engine.state.duration == Duration.zero) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _restoreSeeking(
  PlaybackEngine engine,
  bool Function() current,
) async {
  final native = engine.player.platform;
  if (native is! NativePlayer) return;
  try {
    for (var i = 0; i < 50 && current() && !await engine.holdsFrame(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!native.disposed) {
      await native.setProperty('hr-seek-framedrop', 'no');
    }
  } on Object catch (error) {
    if (!native.disposed) _log.info('Could not restore exact seeking: $error');
  }
}
