import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../settings/video_compatibility.dart';
import '../settings/video_formats.dart';
import 'compatibility_pattern.dart';
import 'compatibility_probe_cleanup.dart';
import 'compatibility_result.dart';
import 'video_compatibility.dart';

export 'compatibility_result.dart';

final _log = Logger('sentorr.player.compatibility');

/// A tiny local test corpus with real video decoding and surface presentation.
/// These 1920×804 clips deliberately exercise non-aligned movie dimensions.
enum CompatibilityClip {
  h264('H.264 · 8-bit', 'compat_h264.mp4', VideoFormat.h264),
  hevc('HEVC · 8-bit', 'compat_hevc.mp4', VideoFormat.hevc),
  main10('HEVC · 10-bit', 'compat_hevc10.mp4', VideoFormat.hevc10),
  av1('AV1 · 10-bit', 'compat_av1.mp4', VideoFormat.av1),
  vp9('VP9 · 8-bit', 'compat_vp9.webm', VideoFormat.vp9);

  const CompatibilityClip(this.label, this.file, this.format);
  final String label;
  final String file;
  final VideoFormat format;

  String get uri => 'asset:///assets/playback_compatibility/$file';
}

typedef CompatibilityProbeFactory = CompatibilityProbe Function({
  required Future<void> Function(VideoController?) onVideo,
  required void Function(CompatibilityClip) onClip,
});

/// Only used by the explicit local Detect best configuration action. No
/// watching history, network access, reports or device profile are involved.
/// Each candidate owns a fresh player so the previous candidate's decoder or
/// output state cannot affect the next. The dialog supplies the real Video
/// widget and detaches it before the native player is disposed.
class CompatibilityProbe {
  CompatibilityProbe({required this.onVideo, required this.onClip});

  final Future<void> Function(VideoController?) onVideo;
  final void Function(CompatibilityClip) onClip;
  bool _cancelled = false;
  bool _interrupted = false;
  bool _initializationTimedOut = false;
  Completer<void> _stop = Completer<void>();

  bool get initializationTimedOut => _initializationTimedOut;

  /// The last test ended early because the app was not on screen, which says
  /// nothing about the configuration. Repeat it once the app is back.
  bool get interrupted => _interrupted;

  void cancel() {
    _cancelled = true;
    if (!_stop.isCompleted) _stop.complete();
  }

  /// Ends the running test without judging it: a hidden app draws no frames,
  /// so its video cannot start or be measured.
  void interrupt() {
    _interrupted = true;
    if (!_stop.isCompleted) _stop.complete();
  }

  /// How [config] played each of [clips]; one it cannot play is left out.
  /// Null when cancelled or its video output never started. [review] repeats
  /// the clips for the visual confirmation step and holds the last frame until
  /// the dialog has chosen whether to keep or reject this configuration.
  Future<Map<CompatibilityClip, CompatibilityResult>?> test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    Player? player;
    VideoCompatibilityController? controller;
    StreamSubscription<String>? errors;
    String? lastError;
    _interrupted = false;
    if (!_cancelled) _stop = Completer<void>();
    try {
      _checkCancellation();
      player = Player(
        configuration: const PlayerConfiguration(
          title: 'Sentorr playback compatibility',
          muted: true,
          protocolWhitelist: ['file'],
        ),
      );
      errors = player.stream.error.listen((error) => lastError = error);
      controller = VideoCompatibilityController(player, config);
      var drawing = false;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => drawing = true)
        ..scheduleFrame();
      try {
        // Attach the initialization error handler before the frame used to
        // mount Video. MediaKit can report an error during that frame.
        await Future.wait<void>([
          onVideo(controller.video),
          Future.any<void>([
            controller.ready,
            _stop.future.then((_) => throw const _ProbeCancelled()),
          ]).timeout(const Duration(seconds: 8)),
        ]);
      } on TimeoutException catch (error, stack) {
        // MediaKit starts its renderer after a frame. Without one, the window
        // is covered or hidden in a way the system did not report.
        if (!drawing) {
          _log.info('Compatibility test interrupted: no frames are drawn');
          _interrupted = true;
          return null;
        }
        _initializationTimedOut = true;
        cancel();
        _log.info(
          'Compatibility test renderer initialization timed out; stopping detection',
          error,
          stack,
        );
        return null;
      }
      _checkCancellation();
      final native = player.platform;
      if (native is! NativePlayer) {
        throw StateError('Native player is unavailable');
      }
      final results = <CompatibilityClip, CompatibilityResult>{};
      for (final clip in clips) {
        _checkCancellation();
        onClip(clip);
        lastError = null;
        try {
          results[clip] = await _play(
            player,
            native,
            controller,
            clip,
            config,
            order,
            reviewing: review != null,
          );
        } on _ProbeCancelled {
          rethrow;
        } catch (error) {
          _log.info(
            '${config.label} cannot play ${clip.label}: '
            '$error${lastError == null ? '' : ' ($lastError)'}',
          );
        }
      }
      if (results.isEmpty) return results;
      if (review != null) {
        await player.pause();
        _checkCancellation();
        await review();
      }
      _checkCancellation();
      return results;
    } on _ProbeCancelled {
      return null;
    } catch (error, stack) {
      _log.info(
        'Compatibility test rejected ${config.label}: $error${lastError == null ? '' : ' ($lastError)'}',
        error,
        stack,
      );
      return null;
    } finally {
      await errors?.cancel();
      if (player != null) {
        try {
          await onVideo(null);
          await controller?.dispose();
        } catch (error, stack) {
          _log.warning(
            'Could not detach compatibility test video',
            error,
            stack,
          );
        } finally {
          final pending = compatibilityPlayerInitializing(player);
          final disposal = disposeCompatibilityTestPlayer(player);
          if (pending) {
            _log.info(
              'Deferring compatibility test player disposal until initialization completes',
            );
            unawaited(disposal);
          } else {
            await disposal;
          }
        }
      }
    }
  }

  Future<CompatibilityResult> _play(
    Player player,
    NativePlayer native,
    VideoCompatibilityController controller,
    CompatibilityClip clip,
    VideoCompatibility config,
    int order, {
    required bool reviewing,
  }) async {
    final expected = config.resolve();
    // A clip this output could not show leaves mpv's video track off.
    await native.setProperty('vid', 'auto');
    await player.open(Media(clip.uri));
    await _advance(player, const Duration(milliseconds: 700));
    await controller.video.waitUntilFirstFrameRendered.timeout(
      const Duration(seconds: 4),
    );
    final before = await _dropCounters(native);
    await _advance(player, Duration(milliseconds: reviewing ? 3000 : 2300));
    final after = await _dropCounters(native);
    final vo = await native.getProperty('current-vo');
    if (vo != expected.vo) {
      throw StateError('Requested ${expected.vo}; active output is $vo');
    }
    await _verifyDimensions(native);
    final decoder = (await native.getProperty('hwdec-current')).trim();
    final accelerated =
        decoder.isNotEmpty && decoder != 'no' && decoder != 'auto';
    if (!accelerated &&
        (config.decoder == VideoDecoderMode.hardware ||
            config.decoder == VideoDecoderMode.copyBack ||
            expected.isDirect)) {
      throw StateError('Hardware decoding never became active');
    }
    _checkDecoder(expected.hwdec, decoder, accelerated);
    _checkCancellation();
    var mismatch = false;
    if (!reviewing && !expected.isDirect) {
      // Capture after timing the sample so readback stalls do not influence
      // the playback measurement. Some renderers cannot read back pixels.
      await player.pause();
      mismatch =
          await readCompatibilityPattern(player) == PatternReadback.incorrect;
    }
    return CompatibilityResult(
      config: config,
      order: order,
      hardware: accelerated,
      droppedFrames: _dropDelta(before, after),
      patternMismatch: mismatch,
    );
  }

  void _checkCancellation() {
    if (_cancelled || _interrupted) throw const _ProbeCancelled();
  }

  Future<void> _advance(Player player, Duration target) async {
    final watch = Stopwatch()..start();
    while (player.state.position < target) {
      _checkCancellation();
      if (player.state.completed ||
          watch.elapsed > const Duration(seconds: 5)) {
        throw StateError(
          'Video did not advance to ${target.inMilliseconds} ms',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    _checkCancellation();
  }
}

class _ProbeCancelled implements Exception {
  const _ProbeCancelled();
}

void _checkDecoder(String? requested, String active, bool accelerated) {
  if (requested == 'no' && accelerated) {
    throw StateError('Requested software decoding; active decoder is $active');
  }
  if (!accelerated || requested == null || requested == 'auto') return;
  final matches = requested == 'auto-copy'
      ? active.endsWith('-copy')
      : active == requested;
  if (!matches) {
    throw StateError('Requested $requested; active decoder is $active');
  }
}

Future<void> _verifyDimensions(NativePlayer player) async {
  Future<int?> dimension(String crop, String normal) async =>
      int.tryParse(await player.getProperty(crop)) ??
      int.tryParse(await player.getProperty(normal));
  final width = await dimension(
    'video-out-params/crop-w',
    'video-out-params/w',
  );
  final height = await dimension(
    'video-out-params/crop-h',
    'video-out-params/h',
  );
  if (width != 1920 || height != 804) {
    throw StateError('Expected 1920×804 video; active video is $width×$height');
  }
}

Future<List<int?>> _dropCounters(NativePlayer player) async => [
  int.tryParse(await player.getProperty('decoder-frame-drop-count')),
  int.tryParse(await player.getProperty('frame-drop-count')),
];

int? _dropDelta(List<int?> before, List<int?> after) {
  var total = 0;
  var measured = false;
  for (var i = 0; i < before.length; i++) {
    final start = before[i];
    final end = after[i];
    if (start != null && end != null) {
      measured = true;
      total += max(0, end - start);
    }
  }
  return measured ? total : null;
}
