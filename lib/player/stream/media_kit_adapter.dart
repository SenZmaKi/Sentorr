import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../../settings/streaming_settings.dart';
import '../../ui/shared/android_tv.dart';

final _log = Logger('sentorr.player.stream');

/// Plays a [TorrentStream] endpoint in MediaKit with bounded native caching,
/// and keeps engine reads in step with seeks.
class MediaKitTorrentAdapter {
  MediaKitTorrentAdapter(this.player, {this.settings, this.isAndroidTv});

  final Player player;
  final StreamingSettings Function()? settings;
  final Future<bool> Function()? isAndroidTv;

  /// Seconds mpv reads ahead of the position.
  static const forwardSeconds = 60;

  /// Must exceed the engine's piece wait, or mpv abandons slow reads.
  static const httpTimeoutSeconds = 60;

  /// The engine's piece wait is the viewer's stall timeout (up to minutes),
  /// so mpv waits at least that long plus a margin for the reply.
  static int networkTimeoutFor(Duration pieceTimeout) =>
      max(httpTimeoutSeconds, pieceTimeout.inSeconds + 15);

  /// Plays [stream] from [start], or its beginning.
  Future<void> open(
    TorrentStream stream, {
    Duration? start,
    required bool Function() isCurrent,
    bool Function()? canAutoplay,
    Duration? pieceTimeout,
  }) async {
    // A claimed or parked session keeps the timeout it was opened with.
    await configure(pieceTimeout: pieceTimeout);
    if (!isCurrent()) return;
    await player.open(
      Media(stream.uri.toString(), start: start),
      play: canAutoplay?.call() ?? true,
    );
  }

  /// Cancels the engine's obsolete reads before mpv asks for [position].
  Future<void> seek(
    TorrentStreamSession? session,
    Duration position, {
    required bool Function() isCurrent,
  }) async {
    _log.fine('Seeking to $position');
    try {
      await session?.prepareSeek();
    } on TorrentStreamException catch (error) {
      // A closing session has nothing left to cancel.
      _log.info('Seek preparation skipped: $error');
    }
    if (isCurrent()) await player.seek(position);
  }

  Future<void> _commands = Future.value();

  /// Serialize property writes so the latest edit wins during rapid changes.
  Future<void> updateBuffers() {
    final s = settings?.call() ?? const StreamingSettings();
    final next = _commands.then((_) => _setBuffers(s));
    _commands = next.catchError((Object _) {});
    return next;
  }

  /// Applies [mode] (or the current setting) to libmpv's `hwdec` property.
  Future<void> updateVideoDecoder([VideoDecoderMode? mode]) {
    final selected =
        mode ??
        (settings?.call() ?? const StreamingSettings()).videoDecoderMode;
    final next = _commands.then((_) => _setVideoDecoder(selected, force: true));
    _commands = next.catchError((Object _) {});
    return next;
  }

  Future<bool> _resolveAndroidTv() async {
    if (isAndroidTv case final check?) return check();
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    return detectAndroidTv();
  }

  Future<void> _setVideoDecoder(
    VideoDecoderMode mode, {
    required bool force,
  }) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    final tv = await _resolveAndroidTv();
    if (!force && mode == VideoDecoderMode.auto && !tv) return;
    final value = mode.hwdecValue(isAndroidTv: tv);
    _log.info('Setting mpv hwdec=$value (mode=${mode.name}, tv=$tv)');
    await native.setProperty('hwdec', value);
  }

  Future<void> _setBuffers(StreamingSettings s) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    for (final MapEntry(:key, :value) in {
      'cache-pause-wait': '${s.playbackResumeBufferSeconds}',
      'demuxer-max-bytes': '${s.playerForwardBufferMiB * 1024 * 1024}',
      'demuxer-max-back-bytes': '${s.playerBackwardBufferMiB * 1024 * 1024}',
    }.entries) {
      await native.setProperty(key, value);
    }
  }

  Future<void> configure({
    bool streaming = true,
    Duration? pieceTimeout,
  }) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    final s = settings?.call() ?? const StreamingSettings();
    final wait = pieceTimeout ?? Duration(seconds: s.pieceTimeoutSeconds);
    for (final MapEntry(:key, :value) in {
      if (streaming) ...{
        'network-timeout': '${networkTimeoutFor(wait)}',
        'cache': 'yes',
        'cache-secs': '$forwardSeconds',
        'cache-pause': 'yes',
        'cache-pause-initial': 'yes',
      },
    }.entries) {
      await native.setProperty(key, value);
    }
    await _setVideoDecoder(s.videoDecoderMode, force: false);
    await updateBuffers();
  }
}
