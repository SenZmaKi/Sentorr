import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../hot_restart.dart';

import 'frame.dart';
import 'seek_frame_gate.dart';

final _log = Logger('sentorr.player.preview');

/// One paused decoder, independent of the visible player's position and tracks.
enum PreviewSeekMode { exact, keyframe }

/// Produces one seek-preview frame at a time for [PreviewController].
abstract interface class FrameExtractor {
  /// The decoded frame's time, when known, after [extract].
  Duration? get framePosition;

  /// Diagnostics of the last [extract], shown in Stats for Nerds.
  Map<String, Object?> get timings;

  Future<PreviewFrame?> extract(String source, Duration target);
  Future<void> dispose();
}

class PreviewExtractor implements FrameExtractor {
  PreviewExtractor({this.mode = PreviewSeekMode.keyframe});
  final PreviewSeekMode mode;
  @override
  Duration? framePosition;
  @override
  Map<String, Object?> timings = {};
  Player? _player;
  String? _source;
  int? _width, _height;
  SeekFrameGate? _gate;

  @override
  Future<PreviewFrame?> extract(String source, Duration target) async {
    framePosition = null;
    timings = {'cold': _source != source, 'mode': mode.name, 'phase': 'open'};
    final total = Stopwatch()..start();
    var player = _player;
    if (player == null) {
      player = _player = Player(
        configuration: const PlayerConfiguration(bufferSize: 1024 * 1024),
      );
      // Its mpv callback must be detached before a debug hot restart too.
      _restartReady = _hotRestart(PlayerHotRestart.register, player);
    }
    final native = player.platform as NativePlayer;
    await native.getProperty('idle-active');
    final gate = _gate ??= SeekFrameGate(native);
    if (_source != source) {
      for (final entry in {
        'vo': 'null',
        'vid': 'auto',
        'audio': 'no',
        'sid': 'no',
        'hwdec': 'no',
        'vd-lavc-threads': '2',
        'demuxer-readahead-secs': '0',
        'demuxer-max-bytes': '1048576',
        'network-timeout': '2',
      }.entries) {
        await native.setProperty(entry.key, entry.value);
      }
      await player.open(Media(source), play: false);
      final loading = Stopwatch()..start();
      while (double.tryParse(await native.getProperty('time-pos')) == null ||
          await native.getProperty('seeking') != 'no') {
        if (loading.elapsed > const Duration(seconds: 2)) {
          timings['failureStage'] = 'open';
          return null;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final width =
          double.tryParse(await native.getProperty('video-params/dw')) ??
          double.tryParse(await native.getProperty('video-params/w'));
      final height =
          double.tryParse(await native.getProperty('video-params/dh')) ??
          double.tryParse(await native.getProperty('video-params/h'));
      if (width == null || height == null || width <= 0 || height <= 0) {
        timings['failureStage'] = 'source-dimensions';
        return null;
      }
      final scale = math.min(1.0, math.min(240 / width, 136 / height));
      _width = (width * scale).floor().clamp(1, 240);
      _height = (height * scale).floor().clamp(1, 136);
      // Built into mpv 0.36: unlike FFmpeg's scale filter, available in the
      // packaged runtime. Explicit display size also normalizes pixel aspect.
      await native.command([
        'vf',
        'set',
        'format=w=$_width:h=$_height:dw=$_width:dh=$_height:convert=yes',
      ]);
      _source = source;
    }
    timings['targetWidth'] = _width;
    timings['targetHeight'] = _height;
    timings['openMs'] = total.elapsedMilliseconds;
    timings['phase'] = 'seek';
    final seekingWatch = Stopwatch()..start();
    gate.begin();
    await native.command([
      'seek',
      '${target.inMilliseconds / 1000}',
      mode == PreviewSeekMode.exact ? 'absolute+exact' : 'absolute+keyframes',
    ]);
    // The command reply confirms the seek was issued; mpv clears seeking
    // after the new frame restarts. Keyframes can be far from the target.
    final deadline = Stopwatch()..start();
    var restarted = false;
    while (deadline.elapsed < const Duration(seconds: 2)) {
      restarted = restarted || gate.ready;
      final seeking = await native.getProperty('seeking');
      final position = double.tryParse(await native.getProperty('time-pos'));
      if (restarted &&
          (seeking == 'no' || seeking == 'false') &&
          position != null &&
          (mode == PreviewSeekMode.keyframe ||
              (position - target.inMilliseconds / 1000).abs() < 0.1)) {
        framePosition = Duration(milliseconds: (position * 1000).round());
        timings['seekMs'] = seekingWatch.elapsedMilliseconds;
        timings['phase'] = 'capture';
        final capture = Stopwatch()..start();
        final outputWidth = int.tryParse(
          await native.getProperty('video-out-params/w'),
        );
        final outputHeight = int.tryParse(
          await native.getProperty('video-out-params/h'),
        );
        timings['outputWidth'] = outputWidth;
        timings['outputHeight'] = outputHeight;
        // Never copy a full-resolution frame if reconfiguration failed.
        if (outputWidth != _width || outputHeight != _height) {
          timings['failureStage'] = 'resize';
          return null;
        }
        // Raw BGR0: MediaKit's JPEG option encodes in pure Dart, only for
        // Flutter to decode it again.
        final image = _frame(await player.screenshot(format: null));
        timings['captureMs'] = capture.elapsedMilliseconds;
        timings['phase'] = 'done';
        if (image == null) timings['failureStage'] = 'capture';
        return image;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    timings['failureStage'] = 'seek';
    return null;
  }

  /// MediaKit returns raw rows without their size; derive the row length
  /// from the target height and reject anything larger than the target.
  PreviewFrame? _frame(Uint8List? pixels) {
    final width = _width!, height = _height!;
    if (pixels == null || pixels.length % height != 0) return null;
    final rowBytes = pixels.length ~/ height;
    if (rowBytes < width * 4 || rowBytes > (width + 64) * 4) {
      timings['failureStage'] = 'capture-dimensions';
      return null;
    }
    // mpv's screenshot-raw is BGR0, whose unused fourth byte is zero.
    // Flutter's BGRA decoder treats it as alpha, so make video opaque.
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        pixels[y * rowBytes + x * 4 + 3] = 255;
      }
    }
    return PreviewFrame(pixels, width, height, rowBytes);
  }

  Future<void>? _restartReady;

  static Future<void> _hotRestart(
    Future<void> Function(Player) call,
    Player player,
  ) => call(player).catchError((Object error) {
    _log.fine('Preview hot-restart hook unavailable: $error');
  });

  @override
  Future<void> dispose() async {
    final player = _player;
    final restartReady = _restartReady;
    _player = null;
    _restartReady = null;
    _source = null;
    _width = _height = null;
    _gate?.dispose();
    _gate = null;
    if (player == null) return;
    await restartReady;
    await _hotRestart(PlayerHotRestart.unregister, player);
    await player.dispose();
  }
}
