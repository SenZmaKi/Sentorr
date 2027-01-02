import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/ffi/ffi.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
// MediaKit 2.0.1 owns a single Android surface per native player. Its public
// VideoController API does not expose a way to change the output driver.
// ignore: implementation_imports
import 'package:media_kit_video/src/video_controller/android_video_controller/android_video_controller.dart';

import '../settings/picture_settings.dart';
import '../settings/video_compatibility.dart';
import '../settings/video_formats.dart';
import 'video_preload_hook.dart';

part 'video_compatibility_deinterlacing.dart';
part 'video_compatibility_formats.dart';
part 'video_compatibility_surface.dart';
part 'video_compatibility_verify.dart';

final _log = Logger('sentorr.player.video');

/// Changes the existing native player's video pipeline. The media, HTTP
/// connection, torrent session, audio/subtitle tracks and playback queue remain
/// owned by that player, including during a renderer change.
class VideoCompatibilityController {
  VideoCompatibilityController(
    this.player,
    VideoCompatibility initial, {
    this.shouldResume,
    this.preferred,
    this.releaseName,
    this.deinterlacing,
    this.onConfigured,
  }) : _selected = initial.normalized() {
    final native = _output = _selected.resolve();
    video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        hwdec: native.hwdec,
        vo: native.vo,
      ),
    );
    ready = _initialize();
  }

  final Player player;

  /// The user, focus handling or sleep timer can withdraw playback intent
  /// while the renderer is being reinitialized.
  final bool Function()? shouldResume;

  /// The configuration chosen for a format, or for one it does not know.
  /// Without it every video keeps the last applied configuration.
  final VideoCompatibility Function(VideoFormat? format)? preferred;

  /// What the opened video was released as, a hint at its bit depth.
  final String? Function()? releaseName;

  /// The viewer's choice, left to mpv's own default without it.
  final Deinterlacing Function()? deinterlacing;

  /// Called whenever the output or decoder in use may have changed.
  final void Function()? onConfigured;
  late final VideoController video;
  late final Future<void> ready;
  VideoCompatibility _selected;
  late VideoNativeConfiguration _output;
  VideoNativeConfiguration get _configured => _output;
  set _configured(VideoNativeConfiguration value) {
    _output = value;
    onConfigured?.call();
  }

  AndroidVideoController? _android;
  String? _defaultHwdec;
  String _detachedTrack = 'auto';
  bool _videoDetached = false;
  VideoPreloadHook? _preload;
  VideoFormat? _format;
  bool _fallback = false;

  /// Counts opened files, so checks on an earlier one end.
  int _epoch = 0;
  Future<void> _commands = Future.value();
  bool _closed = false, _switching = false, _uncertain = false;

  /// The first surface is on its way and its video waits to be bound to it.
  bool _awaitingSurface = false;

  VideoCompatibility get selected => _selected;

  /// Whether the output in use is one mpv can draw nothing on.
  bool get isDirect => _output.isDirect;

  /// The open video's format, null when unknown or not one with its own choice.
  VideoFormat? get format => _format;

  /// Whether this video plays differently from its chosen configuration
  /// because it could not use it.
  bool get usingFallback => _fallback;
  bool get switching => _switching;
  bool get needsRecovery => _uncertain;
  bool get supportsFrameCapture =>
      !_switching && !_uncertain && !_selected.resolve().isDirect;

  /// How the open video is really being decoded; null until it is.
  Future<VideoDecoderMode?> activeDecoder() async {
    final native = player.platform;
    if (_closed || native is! NativePlayer || native.disposed) return null;
    return decoderModeOf(await native.getProperty('hwdec-current'));
  }

  Future<void> _initialize() async {
    final controller = await video.platform.future;
    if (_closed) return;
    if (_selected.resolve().hwdec == null) {
      _defaultHwdec = controller.configuration.hwdec;
    }
    if (controller is AndroidVideoController) {
      _android = controller;
      // A resize or recreated surface must reattach using the CURRENT output
      // configuration, not MediaKit's original constructor configuration.
      // Keep the existing native texture and its resize/disposal lifecycle.
      controller.wid.removeListener(controller.widListener);
      controller.wid.addListener(_surfaceChanged);
    }
    final native = player.platform;
    if (native is NativePlayer) _deinterlace(native, _configured);
    // MediaKit has just turned Android's fonts off, for want of the
    // configuration [shareSystemFonts] gives them.
    if (_android != null && native is NativePlayer) {
      await native.setProperty('sub-font-provider', 'auto');
    }
    if (preferred != null && native is NativePlayer) {
      _preload = VideoPreloadHook(
        native,
        (expired) => _preloaded(native, expired),
      );
    }
  }

  /// Plays with [configuration], or goes back to the one before if that fails.
  /// Without [restore] it stays, as when the one before cannot play the video.
  Future<void> apply(VideoCompatibility configuration, {bool restore = true}) {
    final next = configuration.normalized();
    final operation = _commands.then((_) async {
      if (_closed) throw StateError('The video player is closed');
      if (_selected == next && !_uncertain) return;
      await ready;
      if (_closed) throw StateError('The video player is closed');
      final native = player.platform;
      if (native is! NativePlayer) {
        throw UnsupportedError('Video compatibility requires a native player');
      }
      await _apply(native, next, restore: restore);
    });
    _commands = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  /// Applies a changed [deinterlacing] choice to the open video.
  void updateDeinterlacing() {
    _commands = _commands
        .then((_) async {
          await ready;
          final native = player.platform;
          if (native is! NativePlayer) return;
          await _locked(() async {
            if (!_closed && !native.disposed) {
              _deinterlace(native, _configured);
            }
          });
        })
        .catchError((Object error) {
          _log.info('Could not change deinterlacing: $error');
        });
  }

  // MediaKit's Android surface listener takes the surface lock before the
  // player lock. Follow that order for commands only, never while waiting for
  // a decoded frame: verification may itself require a new surface callback.
  Future<T> _locked<T>(Future<T> Function() operation) {
    final android = _android;
    return android == null
        ? NativePlayer.lock.synchronized(operation)
        : android.lock.synchronized(
            () => NativePlayer.lock.synchronized(operation),
          );
  }

  Future<void> _apply(
    NativePlayer native,
    VideoCompatibility next, {
    required bool restore,
  }) async {
    final previous = _selected;
    final old = previous.resolve(), target = next.resolve();
    final oldHwdec = await _hwdec(old), newHwdec = await _hwdec(target);
    if (old.vo == target.vo && oldHwdec == newHwdec && !_uncertain) {
      _selected = next;
      return;
    }
    final rendererChanged =
        _android != null && (old.vo != target.vo || _uncertain);
    final reinitialize = rendererChanged || _uncertain;
    _switching = true;
    try {
      if (rendererChanged && _currentMedia != null) await _surfaceReady(native);
      _log.info('Applying video output ${target.vo}, decoder $newHwdec');
      final media = await _locked(
        () => _change(
          native,
          target,
          newHwdec,
          rendererChanged: rendererChanged,
          reinitialize: reinitialize,
        ),
      );
      if (media != null) await _verifyOutput(native, target, newHwdec, media);
      _selected = next;
      _uncertain = _fallback = false;
    } catch (error, stack) {
      _log.warning(
        'Could not apply video configuration; '
        '${restore ? 'restoring ${previous.label}' : 'keeping ${next.label}'}',
        error,
        stack,
      );
      _uncertain = true;
      if (!restore) {
        // A surface that comes late still gets it.
        _configured = target;
        _selected = next;
      } else if (!_closed) {
        try {
          // A refused decoder usually leaves mpv showing video in software.
          // Put its setting back without interrupting that picture; rebuild
          // the pipeline only when the output itself is gone.
          final rebuild = reinitialize || !await _showing(native, old);
          final media = await _locked(
            () => _change(
              native,
              old,
              oldHwdec,
              rendererChanged: rendererChanged,
              reinitialize: rebuild,
            ),
          );
          // The previous decoder may already have been using software due to
          // codec support. Restore its configured setting and require working
          // video output; Direct Surface and software still require their
          // particular decoder to be active.
          final expected = old.isDirect
              ? 'mediacodec'
              : oldHwdec == 'no'
              ? 'no'
              : 'auto';
          if (media != null) await _verifyOutput(native, old, expected, media);
          _uncertain = false;
        } catch (restoreError, restoreStack) {
          _log.warning(
            'Could not restore the previous video pipeline',
            restoreError,
            restoreStack,
          );
        }
      }
      rethrow;
    } finally {
      _switching = false;
    }
  }

  /// Android makes the surface once the size of the video is known, which can
  /// be a moment after its decoder is. Not under the lock the surface needs.
  Future<void> _surfaceReady(NativePlayer native) async {
    final wid = _android!.wid;
    await _requestSurface(native);
    final clock = Stopwatch()..start();
    while (!_closed &&
        (wid.value ?? 0) == 0 &&
        clock.elapsed < const Duration(seconds: 3)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<Media?> _change(
    NativePlayer native,
    VideoNativeConfiguration config,
    String hwdec, {
    required bool rendererChanged,
    required bool reinitialize,
  }) async {
    if (_closed || native.disposed) {
      throw StateError('The video player is closed');
    }
    final media = _currentMedia;
    final hasVideo =
        media != null &&
        ((player.state.width ?? 0) > 0 ||
            player.state.tracks.video.any(
              (track) => track.id != 'auto' && track.id != 'no',
            ));
    final position = player.state.position;
    if (rendererChanged && media != null && (_android?.wid.value ?? 0) == 0) {
      throw StateError('The Android video surface is unavailable');
    }
    // Set the configuration before releasing the lock so callbacks always
    // restore the same renderer we are trying, including during verification.
    _configured = config;
    _deinterlace(native, config);
    if (!reinitialize) {
      _set(native, 'hwdec', hwdec);
    } else {
      final rawTrack = await native.getProperty('vid');
      if (rawTrack.isNotEmpty && rawTrack != 'no') _detachedTrack = rawTrack;
      final playing = player.state.playing;
      if (playing) _set(native, 'pause', 'yes');
      try {
        // Release the old video decoder. For an output change, reuse the
        // texture's surface; a non-null vo with null wid can crash libmpv.
        _set(native, 'vid', 'no');
        if (rendererChanged) {
          _videoDetached = true;
          _set(native, 'vo', 'null');
          _set(native, 'hwdec', hwdec);
          _bindSurface(native, config.vo, resetTrack: true);
        } else {
          _set(native, 'hwdec', hwdec);
          _set(native, 'vid', _detachedTrack);
        }
        if (media != null) await native.seek(position, synchronized: false);
      } finally {
        if (playing && !native.disposed && (shouldResume?.call() ?? true)) {
          _set(native, 'pause', 'no');
        }
      }
    }
    return hasVideo ? media : null;
  }

  Media? get _currentMedia {
    final playlist = player.state.playlist;
    final index = playlist.index;
    return index >= 0 && index < playlist.medias.length
        ? playlist.medias[index]
        : null;
  }

  Future<String> _hwdec(VideoNativeConfiguration config) async {
    if (config.hwdec case final decoder?) return decoder;
    if (_defaultHwdec case final decoder?) return decoder;
    // Preserve MediaKit's software default on Android emulators even when
    // a session was originally constructed using an explicit decoder.
    if (Platform.isAndroid) {
      final emulator = await const MethodChannel(
        'com.alexmercerind/media_kit_video',
      ).invokeMethod<bool>('Utils.IsEmulator');
      return _defaultHwdec = emulator == true ? 'no' : config.effectiveHwdec();
    }
    return _defaultHwdec = config.effectiveHwdec();
  }

  void _surfaceChanged() {
    if (_awaitingSurface) return;
    final surface = _android;
    final native = player.platform;
    if (_closed || surface == null || native is! NativePlayer) return;
    unawaited(
      _reattachSurface(native, surface).catchError((
        Object error,
        StackTrace stack,
      ) {
        _log.warning('Could not reattach Android video surface', error, stack);
      }),
    );
  }

  /// MediaKit's setProperty discards mpv's status code. Compatibility changes
  /// must distinguish a refused option from an accepted one.
  void _set(NativePlayer native, String name, String value) {
    final property = name.toNativeUtf8(), data = value.toNativeUtf8();
    try {
      final result = native.mpv.mpv_set_property_string(
        native.ctx,
        property.cast(),
        data.cast(),
      );
      if (result < 0) {
        final reason = native.mpv
            .mpv_error_string(result)
            .cast<Utf8>()
            .toDartString();
        throw StateError('mpv rejected $name=$value: $reason');
      }
    } finally {
      calloc.free(property);
      calloc.free(data);
    }
  }

  Future<void> dispose() async {
    _closed = true;
    _preload?.dispose();
    _android?.wid.removeListener(_surfaceChanged);
    await _commands;
  }
}
