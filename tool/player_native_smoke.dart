// Native rendering regression check (macOS):
// python3 -m http.server 18767 --bind 127.0.0.1 \
//   --directory tool/codec_lab/assets/media
// flutter run -d macos -t tool/player_native_smoke.dart
// Override the fixture with --dart-define=SMOKE_MEDIA=http://...
// Add --dart-define=SMOKE_VIDEO_COMPATIBILITY=true to check live decoder changes.
// Run the built executable with SENTORR_COMPATIBILITY_PROBE_SMOKE=1 to run the
// local test corpus and report its candidate ranking without manual review.
// With SMOKE_VIDEO_COMPATIBILITY, also set SENTORR_SMOKE_REJECT_MEDIA to a video
// this machine cannot decode in hardware (e.g. VP8 on a Mac; the server must accept range requests) to check that a
// failed switch restores the previous output and respects a pause.
// SENTORR_HIDDEN_SMOKE=1 instead hides the app during the detection dialog.
// SENTORR_FORMAT_SMOKE=1 instead checks each format gets its own decoder.
// On Android the formats, detection and Direct surface checks all run in turn;
// --dart-define=SMOKE_DIRECT_UNSUPPORTED=<uri> adds the Direct surface fallback
// with a video MediaCodec cannot play, e.g. MJPEG over adb reverse.
// Automated hot restart regression: python3 tool/player/hot_restart_smoke.py
// Keeps this window hidden; checks native video progression after each restart.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/app/bootstrap.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/hot_restart.dart';
import 'package:sentorr/player/lifecycle.dart';
import 'package:sentorr/player/recovery.dart';
import 'package:sentorr/player/video_compatibility.dart';
import 'package:sentorr/settings/video_compatibility.dart';

import 'player/hidden_detection_smoke.dart';
import 'player/video_format_smoke.dart';

Future<void> main() async {
  try {
    await _run();
  } catch (error, stack) {
    // Android drops stderr and whatever is printed right before exiting.
    (Platform.isAndroid ? print : stderr.writeln)(
      'NATIVE_SMOKE_FAIL: $error\n$stack',
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(1);
  }
}

Future<void> _run() async {
  final root = await Directory.systemTemp.createTemp('sentorr-native-smoke-');
  final runtime = await AppRuntime.initialize(
    rootDirectory: root,
    configureLoginStartup: false,
  );
  if (Platform.environment['SENTORR_COMPATIBILITY_PROBE_SMOKE'] == '1') {
    await _verifyCompatibilityProbe();
    await runtime.dispose();
    await root.delete(recursive: true);
    exit(0);
  }
  if (Platform.isAndroid) {
    await verifyVideoFormats();
    const unsupported = String.fromEnvironment('SMOKE_DIRECT_UNSUPPORTED');
    if (unsupported.isNotEmpty) await verifyDirectSurfaceFallback(unsupported);
    await _verifyCompatibilityProbe();
  }
  if (Platform.environment['SENTORR_HIDDEN_SMOKE'] == '1') {
    await verifyHiddenDetection(runtime.container);
    await root.delete(recursive: true);
    exit(0);
  }
  if (Platform.environment['SENTORR_FORMAT_SMOKE'] == '1') {
    await verifyVideoFormats();
    await runtime.dispose();
    await root.delete(recursive: true);
    exit(0);
  }
  final player = Player();
  final compatibility = const bool.fromEnvironment('SMOKE_VIDEO_COMPATIBILITY')
      ? VideoCompatibilityController(
          player,
          const VideoCompatibility(),
          shouldResume: () => _resumeWanted,
        )
      : null;
  Future<void>? disposal;
  Future<void> disposePlayer() => disposal ??= () async {
    await compatibility?.dispose();
    await player.dispose();
  }();
  runtime.container.read(playerLifecycleProvider).register(disposePlayer);
  player.stream.error.listen((error) => print('NATIVE_SMOKE_ERROR: $error'));
  await PlayerHotRestart.register(player);
  final video = compatibility?.video ?? VideoController(player);
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Video(controller: video, controls: NoVideoControls),
      ),
    ),
  );
  await (compatibility?.ready ?? video.platform.future).timeout(
    const Duration(seconds: 20),
  );
  if (compatibility != null) await player.setPlaylistMode(PlaylistMode.single);
  final images = Platform.isMacOS ? _mpvImages() : const ['not checked'];
  if (images.length != 1) {
    print('NATIVE_SMOKE_FAIL: expected one mpv image, found $images');
    exit(1);
  }
  const mediaOverride = String.fromEnvironment('SMOKE_MEDIA');
  final media =
      Platform.environment['SENTORR_SMOKE_MEDIA'] ??
      (mediaOverride.isNotEmpty
          ? mediaOverride
          : compatibility != null
          ? CompatibilityClip.h264.uri
          : 'http://127.0.0.1:18767/bbb_h264.mp4');
  await player.open(Media(media));
  await player.stream.position
      .firstWhere((p) => p.inSeconds >= 2)
      .timeout(const Duration(seconds: 20));
  final width = player.state.width ?? 0;
  print(
    'NATIVE_SMOKE: mpv=$images position=${player.state.position} width=$width',
  );
  if (compatibility != null) {
    await _verifyVideoCompatibility(player, compatibility);
    if (Platform.environment['SENTORR_SMOKE_REJECT_MEDIA'] case final uri?) {
      await _verifyRejectedSwitch(player, compatibility, uri);
    }
    await runtime.dispose();
    await root.delete(recursive: true);
    print('VIDEO_COMPATIBILITY_READY');
    exit(0);
  } else if (const bool.fromEnvironment('SMOKE_HOT_RESTART')) {
    if (width <= 0) exit(1);
    print('HOT_RESTART_READY');
  } else if (const bool.fromEnvironment('SMOKE_SHUTDOWN')) {
    if (width <= 0) exit(1);
    var released = false;
    runtime.container.read(playerLifecycleProvider).register(() async {
      released = true;
    });
    if (const bool.fromEnvironment('SMOKE_CHECKPOINT_FAILURE')) {
      runtime.container.read(playbackRecoveryProvider).checkpoint = () async {
        throw const FileSystemException('injected smoke checkpoint failure');
      };
    }
    await runtime.dispose();
    await runtime.dispose();
    if (!released) throw StateError('Player cleanup was skipped');
    await root.delete(recursive: true);
    print('SHUTDOWN_READY');
    // Match application exit immediately after Dart cleanup completes.
    exit(0);
  } else {
    exit(width > 0 ? 0 : 1);
  }
}

Future<void> _verifyCompatibilityProbe() async {
  final output = ValueNotifier<VideoController?>(null);
  runApp(
    MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: output,
          builder: (_, video, _) => video == null
              ? const SizedBox.expand()
              : Video(
                  key: ObjectKey(video),
                  controller: video,
                  controls: NoVideoControls,
                ),
        ),
      ),
    ),
  );
  final probe = CompatibilityProbe(
    onVideo: (video) async {
      output.value = video;
      await WidgetsBinding.instance.endOfFrame;
    },
    onClip: (clip) => print('PROBE_CLIP ${clip.name}'),
  );
  final candidates = VideoCompatibility.candidates();
  final played = <CompatibilityClip, List<CompatibilityResult>>{};
  for (final (order, candidate) in candidates.indexed) {
    final results = await probe.test(candidate, order) ?? const {};
    for (final MapEntry(key: clip, value: result) in results.entries) {
      (played[clip] ??= []).add(result);
    }
    print(
      'PROBE_RESULT ${candidate.label} '
      '${results.entries.map((e) => '${e.key.name}(hw=${e.value.hardware} '
          'drops=${e.value.droppedFrames} mismatch=${e.value.patternMismatch})').join(' ')}',
    );
  }
  if (played.length != CompatibilityClip.values.length) {
    throw StateError('Only $played could be played');
  }
  for (final MapEntry(key: clip, value: results) in played.entries) {
    results.sort(CompatibilityResult.compare);
    print('PROBE_BEST ${clip.format.label}: ${results.first.config.label}');
  }
  print('PROBE_READY');
}

Future<void> _verifyVideoCompatibility(
  Player player,
  VideoCompatibilityController controller,
) async {
  final native = player.platform as NativePlayer;
  final source = player.state.playlist.medias.single.uri;
  final start = player.state.position;
  await player.pause();
  await controller.apply(
    const VideoCompatibility(decoder: VideoDecoderMode.software),
  );
  if (await native.getProperty('hwdec-current') != 'no' ||
      player.state.playing ||
      player.state.playlist.medias.single.uri != source ||
      (player.state.position - start).abs() > const Duration(seconds: 1)) {
    throw StateError('Software decoder switch changed the current playback');
  }
  await player.play();
  await player.stream.position
      .firstWhere((p) => p > start + const Duration(milliseconds: 500))
      .timeout(const Duration(seconds: 10));
  for (final mode in [VideoDecoderMode.hardware, VideoDecoderMode.copyBack]) {
    final config = VideoCompatibility(decoder: mode);
    if (!VideoCompatibility.candidates().contains(config)) continue;
    await controller.apply(config);
    if (player.state.playlist.medias.single.uri != source ||
        !player.state.playing) {
      throw StateError('${mode.label} changed the current playback');
    }
    print(
      'VIDEO_COMPATIBILITY_SMOKE: ${mode.label} '
      'active=${await native.getProperty('hwdec-current')} / '
      '${await native.getProperty('current-vo')}',
    );
  }
  if (VideoCompatibility.renderers().contains(
    VideoRendererMode.directSurface,
  )) {
    await _verifyDirectSurface(player, controller);
  }
  await controller.apply(const VideoCompatibility());
  if (controller.selected != const VideoCompatibility() ||
      await native.getProperty('hwdec') == 'no' && !Platform.isAndroid ||
      player.state.playlist.medias.single.uri != source ||
      !player.state.playing) {
    throw StateError('Auto decoder switch changed the current playback');
  }
  print(
    'VIDEO_COMPATIBILITY_SMOKE: '
    'active=${await native.getProperty('hwdec-current')} / '
    '${await native.getProperty('current-vo')}, '
    'position=${player.state.position}',
  );
}

/// Changes Android's renderer on the running player, then pauses in the
/// middle of the change back: the picture must return and stay paused.
Future<void> _verifyDirectSurface(
  Player player,
  VideoCompatibilityController controller,
) async {
  final native = player.platform as NativePlayer;
  const direct = VideoCompatibility(
    decoder: VideoDecoderMode.hardware,
    renderer: VideoRendererMode.directSurface,
  );
  await controller.apply(direct);
  final before = player.state.position;
  await Future<void>.delayed(const Duration(milliseconds: 800));
  print(
    'VIDEO_COMPATIBILITY_SURFACE: ${await native.getProperty('current-vo')} / '
    '${await native.getProperty('hwdec-current')} '
    'position=$before -> ${player.state.position}',
  );
  if (!player.state.playing || controller.supportsFrameCapture) {
    throw StateError('Direct surface did not keep playing');
  }
  final back = controller.apply(const VideoCompatibility());
  _resumeWanted = false;
  await player.pause();
  await back;
  await Future<void>.delayed(const Duration(milliseconds: 500));
  final paused = await native.getProperty('pause');
  print(
    'VIDEO_COMPATIBILITY_SURFACE: ${await native.getProperty('current-vo')} '
    'pause=$paused width=${await native.getProperty('video-out-params/w')}',
  );
  _resumeWanted = true;
  if (paused != 'yes') throw StateError('A pause was undone by the switch');
  await player.play();
}

/// Stands in for the viewer's playback intent.
bool _resumeWanted = true;

/// A decoder the video cannot use must fail, put the working output back and
/// leave playback running, or paused if the viewer paused meanwhile.
Future<void> _verifyRejectedSwitch(
  Player player,
  VideoCompatibilityController controller,
  String uri,
) async {
  final native = player.platform as NativePlayer;
  const hardware = VideoCompatibility(decoder: VideoDecoderMode.hardware);
  await player.open(Media(uri));
  await player.stream.position
      .firstWhere((p) => p > const Duration(seconds: 1))
      .timeout(const Duration(seconds: 20));
  for (final resume in [true, false]) {
    _resumeWanted = resume;
    final before = player.state.position;
    var rejected = false;
    try {
      final switching = controller.apply(hardware);
      if (!resume) {
        // The viewer pauses while the new decoder is still being verified.
        unawaited(
          Future<void>.delayed(const Duration(seconds: 1), player.pause),
        );
      }
      await switching;
    } on StateError catch (error) {
      rejected = true;
      print('VIDEO_COMPATIBILITY_REJECTED: ${error.message}');
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    final paused = await native.getProperty('pause');
    final width = await native.getProperty('video-out-params/w');
    print(
      'VIDEO_COMPATIBILITY_ROLLBACK: resume=$resume pause=$paused '
      'width=$width vo=${await native.getProperty('current-vo')} '
      'hwdec=${await native.getProperty('hwdec')} '
      'position=$before -> ${player.state.position}',
    );
    if (!rejected ||
        controller.needsRecovery ||
        controller.selected != const VideoCompatibility() ||
        await native.getProperty('hwdec') != 'auto' ||
        (int.tryParse(width) ?? 0) <= 0 ||
        paused != (resume ? 'no' : 'yes') ||
        player.state.position < before) {
      throw StateError('A rejected switch did not restore playback');
    }
  }
  _resumeWanted = true;
}

// Detect the duplicate-image condition from the user's macOS crash reports.
List<String> _mpvImages() {
  final native = DynamicLibrary.process();
  final count = native.lookupFunction<Uint32 Function(), int Function()>(
    '_dyld_image_count',
  );
  final name = native
      .lookupFunction<
        Pointer<Uint8> Function(Uint32),
        Pointer<Uint8> Function(int)
      >('_dyld_get_image_name');
  return [
    for (var i = 0; i < count(); i++)
      if (_string(name(i)).contains('/Mpv.framework/')) _string(name(i)),
  ];
}

String _string(Pointer<Uint8> pointer) {
  var length = 0;
  while (pointer[length] != 0) {
    length++;
  }
  return utf8.decode(pointer.asTypedList(length));
}
