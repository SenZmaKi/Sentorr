import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/stream_status.dart';
import 'package:sentorr/player/warm/provider.dart';
import 'package:sentorr/player/warm/warm_playback.dart';
import 'package:sentorr/player/warm/warm_request.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_paths.dart';
import '../support/fake_playback.dart';
import '../support/native_video.dart';
import '../support/native_video_output.dart';

/// The app's own engine and providers over real mpv, on a film served as a
/// paired device's is. Silent: this device's volume is 0.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const library =
      'build/macos/Build/Products/Debug/Sentorr.app/Contents/Frameworks/Mpv.framework/Mpv';
  final video = File('tool/codec_lab/assets/media/tracks_subtitles.mkv');
  // Watched before, since so short a film is not noted the first time.
  final film = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Film'),
  );
  final seen = WatchEntry.of(
    film,
    position: _seconds(1),
    duration: _seconds(10),
  );
  final skip =
      !Platform.isMacOS || !File(library).existsSync() || !video.existsSync();
  const restart = MethodChannel('sentorr/player_hot_restart');

  late NativeVideoOutput output;
  late HttpServer server;
  late ProviderContainer container;
  late List<String?> requests;
  Completer<void>? gate;

  setUp(() async {
    if (skip) return;
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    initializeBundledVideo(library);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(restart, (_) async => null);
    output = NativeVideoOutput(File(library).absolute.path);
    requests = [];
    gate = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request.headers.value('range'));
      await gate?.future;
      await _serve(request, video);
    });
    final paths = await temporaryAppPaths();
    final network = NetworkClient(http2: false, logging: false);
    container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(paths),
        networkClientProvider.overrideWithValue(network),
        settingsRepositoryProvider.overrideWithValue(
          SettingsRepository(JsonFileStore(paths.settingsFile)),
        ),
        initialSettingsProvider.overrideWithValue(
          const AppSettings(
            streaming: StreamingSettings(
              playback: PlaybackPreferences(volume: 0),
            ),
          ),
        ),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        torrentEngineProvider.overrideWithValue(FakeStreamingEngine()),
        ...watchHistoryOverrides([seen]),
        ...followedSeriesOverrides(),
        ...watchListsOverrides(),
        ...libraryOverrides(),
      ],
    );
    addTearDown(() async {
      gate?.complete();
      if (container.exists(playbackEngineProvider)) {
        await container.read(playbackEngineProvider).intent.pause();
      }
      await container.read(warmPlaybackProvider).close();
      container.dispose();
      await _until(() => output.outputs == 0, 'every player to close');
      await server.close(force: true);
      await network.close();
      output.close();
      messenger.setMockMethodCallHandler(restart, null);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  WarmRequest request(double seconds, {double? speed}) => WarmRequest(
    film,
    PeerFile(Uri.parse('http://127.0.0.1:${server.port}/film.mkv'), 'MacBook'),
    position: _seconds(seconds),
    speed: speed,
  );

  void play(PlaybackItem item, OfflineSource source, {double? from}) =>
      container
          .read(playerSessionProvider.notifier)
          .play(
            PlayTitle(item.title),
            queue: PlayQueue(
              items: [item],
              index: 0,
              kind: QueueKind.recommendations,
            ),
            source: source,
            start: from == null ? null : _seconds(from),
          );

  /// Warms, drawing the one frame the output waits for.
  Future<bool> warm(WarmRequest request) {
    final ready = container.read(warmPlaybackProvider).warm(request);
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 20), _drawFrame),
    );
    return ready;
  }

  test('a held frame becomes playback without opening again', () async {
    final asked = request(4, speed: 1.25);
    final settings = container.read(settingsProvider);
    expect(await warm(asked), isTrue);
    expect(output.shown, isNotNull, reason: 'decoded with no widget');
    // Never plays, and nothing is noted, however long it waits.
    final held = container.read(warmPlaybackProvider).state.value!.position!;
    final frame = output.shown;
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(output.shown, frame);
    expect(container.read(watchHistoryProvider), [same(seen)]);
    expect(container.read(settingsProvider), same(settings));

    final opens = requests.length;
    play(asked.item, asked.source, from: 7);
    final clock = Stopwatch()..start();
    final engine = container.listen(playbackEngineProvider, (_, _) {}).read();
    expect((engine.state.position - held).inMilliseconds.abs(), lessThan(50));
    await _until(
      () => engine.state.playing && engine.state.position > _seconds(7.06),
      'playback from the new position',
    );
    debugPrint('Landed 3 s on in ${clock.elapsedMilliseconds}ms');
    expect(requests, hasLength(opens), reason: 'the film was not opened again');
    expect(output.outputs, 1);
    expect(output.shown, isNot(frame));
    expect(engine.state.volume, 0, reason: "volume stays this device's");
    expect(engine.state.rate, 1.25);
    await engine.intent.pause();
    await _until(
      () =>
          container.read(watchHistoryProvider).single.position != seen.position,
      'progress once it plays here',
    );
    expect(
      container.read(watchHistoryProvider).single.position,
      greaterThanOrEqualTo(_seconds(7)),
    );
    final saved = container.read(settingsProvider).streaming.playback;
    expect(saved.speed, 1.25);
    expect(saved.volume, 0);
  }, skip: skip);

  test('landing where the frame is held needs no seek', () async {
    final asked = request(4);
    expect(await warm(asked), isTrue);
    play(asked.item, asked.source, from: 4);
    final clock = Stopwatch()..start();
    final engine = container.listen(playbackEngineProvider, (_, _) {}).read();
    await _until(() => engine.state.position > _seconds(4.06), 'playback');
    debugPrint('Landed in place in ${clock.elapsedMilliseconds}ms');
    expect(engine.seekGeneration, 0);
  }, skip: skip);

  test('unused, it leaves no player, history or setting behind', () async {
    final settings = container.read(settingsProvider);
    expect(await warm(request(4, speed: 1.5)), isTrue);
    expect(output.outputs, 1);
    await container.read(warmPlaybackProvider).drop();
    expect(output.outputs, 0);
    expect(container.read(watchHistoryProvider), [same(seen)]);
    expect(container.read(settingsProvider), same(settings));
  }, skip: skip);

  test('a device that never answers does not hold up playback here', () async {
    gate = Completer();
    final stuck = warm(request(4));
    await _until(() => requests.isNotEmpty, 'the request');
    final item = PlaybackItem(
      title: ImdbTitle(id: 'tt2', title: 'Other'),
    );
    play(item, LocalFile(video.absolute.path));
    final engine = container.listen(playbackEngineProvider, (_, _) {}).read();
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 20), _drawFrame),
    );
    expect(await stuck, isFalse);
    await _until(
      () =>
          engine.streaming.status.value?.stage == StreamStage.streaming &&
          engine.state.position > _seconds(0.3),
      'the local film',
    );
    expect(engine.streaming.item!.id, 'tt2');
    expect(container.read(warmPlaybackProvider).state.value, isNull);
  }, skip: skip);

  test('a file that cannot be read fails with a reason', () async {
    final broken = request(4);
    final unreadable = WarmRequest(
      broken.item,
      PeerFile(Uri.parse('http://127.0.0.1:1/film.mkv'), 'MacBook'),
      position: broken.position,
    );
    expect(await warm(unreadable), isFalse);
    final state = container.read(warmPlaybackProvider).state.value!;
    expect(state.stage, WarmStage.failed);
    expect(state.problem, isNotEmpty);
    await _until(() => output.outputs == 0, 'the player to close');
  }, skip: skip);
}

Duration _seconds(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// Tests draw only when told to, unlike the app, which is asked for a frame.
void _drawFrame() => WidgetsBinding.instance
  ..handleBeginFrame(Duration.zero)
  ..handleDrawFrame();

Future<void> _until(bool Function() ready, String what) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 15)) fail('Never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
}

Future<void> _serve(HttpRequest request, File file) async {
  final length = await file.length();
  final range = RegExp(r'bytes=(\d+)-')
      .firstMatch(request.headers.value('range') ?? '');
  final start = int.parse(range?[1] ?? '0');
  final response = request.response
    ..headers.set('accept-ranges', 'bytes')
    ..contentLength = length - start;
  if (range != null) {
    response
      ..statusCode = HttpStatus.partialContent
      ..headers.set('content-range', 'bytes $start-${length - 1}/$length');
  }
  try {
    await response.addStream(file.openRead(start));
    await response.close();
  } on IOException {
    // The player seeked or closed.
  }
}
