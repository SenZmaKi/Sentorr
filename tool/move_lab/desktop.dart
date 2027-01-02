// A hidden, silent Sentorr that does what it is told over loopback, to try
// against a real device. See README.md.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/app/bootstrap.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/move/notifier.dart';
import 'package:sentorr/sync/pairing.dart';
import 'package:sentorr/sync/places.dart';
import 'package:sentorr/sync/service.dart';

import 'binding.dart';
import 'playback_view.dart';

Future<void> main() async {
  LabBinding();
  final root = Directory(Platform.environment['SENTORR_LAB_ROOT']!);
  await const MethodChannel('sentorr/menu_bar_mode')
      .invokeMethod<bool>('setEnabled', {'enabled': true});
  final runtime = await AppRuntime.initialize(
    rootDirectory: root,
    configureLoginStartup: false,
  );
  final container = runtime.container;
  await container.read(devicesProvider.notifier).rename('Lab Mac');
  await container
      .read(settingsProvider.notifier)
      .update(
        (s) => s.copyWith(
          streaming: s.streaming.copyWith(
            pauseOnFocusLoss: false,
            playback: s.streaming.playback.copyWith(volume: 0),
          ),
        ),
      );
  // As the pages that show them would.
  container.listen(moveProvider, (_, _) {});
  container.listen(playbackPlacesProvider, (_, _) {});
  container.listen(linkedControlsProvider, (_, _) {});
  runApp(
    UncontrolledProviderScope(container: container, child: const LabPlayback()),
  );
  // A hidden macOS window is asked for no frames of its own.
  Timer.periodic(
    const Duration(milliseconds: 16),
    (_) => WidgetsBinding.instance.scheduleWarmUpFrame(),
  );
  final port = int.parse(Platform.environment['SENTORR_LAB_PORT'] ?? '47800');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  await for (final request in server) {
    unawaited(_answer(container, request));
  }
}

Future<void> _answer(ProviderContainer container, HttpRequest request) async {
  Object? body;
  final clock = Stopwatch()..start();
  try {
    await _do(container, request.uri);
    body = {'ms': clock.elapsedMilliseconds, ..._state(container)};
  } on Object catch (error) {
    request.response.statusCode = 500;
    body = {'error': '$error'};
  }
  request.response.write(jsonEncode(body));
  await request.response.close();
}

Future<void> _do(ProviderContainer container, Uri uri) async {
  final ask = uri.queryParameters;
  final move = container.read(moveProvider.notifier);
  Duration at() => Duration(seconds: int.parse(ask['at'] ?? '0'));
  PlaybackPlace place() => container
      .read(playbackPlacesProvider)
      .firstWhere((p) => ask['to'] == 'here' ? p.isHere : !p.isHere);
  switch (uri.path) {
    case '/state':
      break;
    case '/join':
      await container.read(pairingProvider.notifier).join((
        host: ask['host'] ?? '127.0.0.1',
        port: int.parse(ask['port']!),
      ));
    case '/pair':
      container.read(pairingProvider.notifier).open();
    case '/confirm':
      await container.read(pairingProvider.notifier).decide(true);
    case '/play':
      container
          .read(playerSessionProvider.notifier)
          .play(
            PlayTitle(ImdbTitle(id: ask['id']!, title: ask['title']!)),
            start: at(),
          );
    case '/open':
      move.opened();
    case '/to':
      final chosen = place();
      await move.choose(chosen);
      move.closed(chosen);
    case '/pause':
      await _controls(container).pause();
    case '/resume':
      await _controls(container).play();
    case '/seek':
      await _controls(container).seek(at());
    case '/next':
      _controls(container).next();
    case '/close':
      _controls(container).close();
    default:
      throw ArgumentError('No such command: ${uri.path}');
  }
}

/// Only while something plays, here or there: asking would open a player.
PlaybackControls _controls(ProviderContainer container) {
  final there = container.read(linkedControlsProvider);
  if (there != null) return there;
  if (container.read(playerSessionProvider) == null) {
    throw StateError('Nothing plays');
  }
  return container.read(localControlsProvider);
}

Map<String, Object?> _state(ProviderContainer container) {
  final pairing = container.read(pairingProvider);
  final session = container.read(playerSessionProvider);
  final there = container.read(linkedPlaybackProvider)?.session;
  final engine = session != null && container.exists(playbackEngineProvider)
      ? container.read(playbackEngineProvider)
      : null;
  return {
    'port': container.read(syncServiceProvider).server.port,
    'pairing': pairing is PairingCompare
        ? pairing.code
        : '${pairing.runtimeType}',
    'places': [
      for (final p in container.read(playbackPlacesProvider))
        {'name': p.name, 'here': p.isHere, 'choosable': p.choosable},
    ],
    'here': session == null
        ? null
        : {
            'item': '${session.current}',
            'stage': engine?.streaming.status.value?.stage.name,
            'playing': engine?.state.playing,
            'positionMs': engine?.state.position.inMilliseconds,
            'volume': engine?.state.volume,
            'peer': engine?.streaming.peerFile?.deviceName,
          },
    'there': there == null
        ? null
        : {'item': '${there.item}', 'status': there.status.name},
    'moveFailed': container.read(moveProvider).failure?.reason.toString(),
  };
}
