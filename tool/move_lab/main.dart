// Dedicated development entry point. Normal app builds never auto-pair.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/app/bootstrap.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/service.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/ui/components/app.dart';
import 'package:torrent_stream/torrent_stream.dart';
import 'package:window_manager/window_manager.dart';

import 'binding.dart';
import 'fixture.dart';
import 'frames.dart';
import 'moves.dart';
import 'options.dart';
import 'outage_check.dart';
import 'partial_source.dart';
import 'seed.dart';

Future<void> main() async {
  LabBinding();
  final options = LabOptions.read();
  final LabOptions(:role, :root) = options;
  AppRuntime? runtime;
  Timer? draw;
  Future<void> Function()? closeSeed;
  var code = 0;
  Map<String, Object?> result;
  try {
    if (!options.shown && Platform.isMacOS) {
      // Out of the Dock, and never activated.
      await const MethodChannel('sentorr/menu_bar_mode')
          .invokeMethod<bool>('setEnabled', {'enabled': true});
    }
    runtime = await AppRuntime.initialize(
      rootDirectory: Directory('${root.path}/$role'),
      configureLoginStartup: false,
    );
    final container = runtime.container;
    await _prepare(container, options);
    if (options.partial && role == 'TV') closeSeed = await startLabSeed(root);
    final peer = await _pair(container, options);
    final frames = Frames(container);
    runApp(
      UncontrolledProviderScope(
        container: container,
        child: options.shown ? const SentorrApp() : const _Playback(),
      ),
    );
    if (options.shown) {
      await windowManager.setTitle('Sentorr · Lab $role');
      await runtime.window.reveal();
      await windowManager.setBounds(
        role == 'Phone'
            ? const Rect.fromLTWH(850, 80, 390, 780)
            : const Rect.fromLTWH(30, 80, 800, 600),
      );
    } else {
      // A hidden macOS window is asked for no frames of its own.
      draw = Timer.periodic(
        const Duration(milliseconds: 16),
        (_) => WidgetsBinding.instance.scheduleWarmUpFrame(),
      );
    }
    await waitFor('the link', () {
      final link = container.read(linkHubProvider).links[peer.id];
      return link != null && link.isOpen && link.clockOffset != null;
    });
    if (options.partial) await keepMetadata(container, root);
    if (role == 'Phone') await playFixture(container, options);
    if (options.shown) return;
    result = {'ok': true};
    if (role == 'Phone') {
      result['taps'] = await moveBackAndForth(container, options, peer.id);
      await File('${root.path}/moved').writeAsString('');
      if (options.outage.isNotEmpty) {
        // Serving, until the launcher has had its way and the TV is through.
        await waitFor(
          'the TV',
          () => File('${root.path}/TV-result.json').existsSync(),
          limit: const Duration(minutes: 3),
        );
      }
    } else {
      await waitFor(
        'the moves',
        // Or could not be made.
        () =>
            File('${root.path}/moved').existsSync() ||
            File('${root.path}/Phone-result.json').existsSync(),
        limit: const Duration(minutes: 3),
      );
      if (options.sidecar) {
        final captions = container
            .read(playbackEngineProvider)
            .streaming
            .subtitles;
        if (!captions.enabled ||
            captions.embeddedTrack?.data != true ||
            !captions.embeddedTrack!.id.contains('Moved caption')) {
          throw StateError('The captions did not come along');
        }
      }
      if (options.outage.isNotEmpty) {
        result.addAll(await checkOutage(container, root, options.outage));
      }
    }
    result['frames'] = frames.seen;
  } on Object catch (error, stack) {
    result = {'ok': false, 'error': '$error', 'stack': '$stack'};
    code = 1;
  }
  final file = File('${root.path}/$role-result.json');
  await File('${file.path}.part').writeAsString(jsonEncode(result));
  await File('${file.path}.part').rename(file.path);
  draw?.cancel();
  await runtime?.dispose().timeout(
    const Duration(seconds: 15),
    onTimeout: () {},
  );
  await closeSeed?.call();
  exit(code);
}

Future<void> _prepare(ProviderContainer container, LabOptions options) async {
  await container.read(devicesProvider.notifier).rename('Lab ${options.role}');
  await container
      .read(settingsProvider.notifier)
      .update(
        (s) => s.copyWith(
          streaming: s.streaming.copyWith(
            pauseOnFocusLoss: false,
            downloadAheadMinutes: options.partial
                ? 1
                : s.streaming.downloadAheadMinutes,
            // Decoded and timed as ever, but not heard.
            playback: s.streaming.playback.copyWith(volume: 0),
          ),
        ),
      );
  if (options.partial) {
    await container
        .read(torrentEngineProvider)
        .configure(
          TorrentEngineSettings(
            transport: TorrentTransport.tcpOnly,
            enableDht: false,
            enableLsd: false,
            enableUpnp: false,
            enableNatPmp: false,
            listenInterfaces: '127.0.0.1:0',
          ),
        );
  }
}

/// The run's folder is private to it. Only public identity crosses it; each
/// process keeps its own private key and data.
Future<PairedDevice> _pair(
  ProviderContainer container,
  LabOptions options,
) async {
  final service = container.read(syncServiceProvider);
  final identity = container.read(devicesProvider).identity;
  final mine = File('${options.root.path}/${options.role}-peer.json');
  await File('${mine.path}.part').writeAsString(
    jsonEncode({
      'id': identity.id,
      'name': identity.name,
      'certificate': identity.certificatePem,
      'pairedAt': DateTime.now().toUtc().toIso8601String(),
      'address': {'host': '127.0.0.1', 'port': service.server.port},
    }),
  );
  await File('${mine.path}.part').rename(mine.path);
  final peer = File(
    '${options.root.path}/${options.role == 'TV' ? 'Phone' : 'TV'}-peer.json',
  );
  await waitFor('the other process', peer.existsSync);
  final device = PairedDevice.fromJson(jsonDecode(await peer.readAsString()))!;
  await service.addPaired(device);
  return device;
}

/// The player's video without its page, whose animations a hidden window does
/// not draw. Shown windows run the whole app.
class _Playback extends ConsumerWidget {
  const _Playback();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(playerSessionProvider.select((s) => s != null));
    if (!open) return const SizedBox.shrink();
    final engine = ref.watch(localControlsProvider).local!.engine;
    return MaterialApp(
      home: Video(
        key: ObjectKey(engine),
        controller: engine.video,
        controls: NoVideoControls,
      ),
    );
  }
}
