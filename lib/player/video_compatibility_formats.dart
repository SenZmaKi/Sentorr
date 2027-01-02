part of 'video_compatibility.dart';

/// Gives each opened video the configuration chosen for its format.
extension _FormatConfiguration on VideoCompatibilityController {
  /// Runs before the file's decoders start, so nothing on screen restarts.
  Future<void> _preloaded(NativePlayer native, bool Function() expired) {
    _epoch++;
    final operation = _commands.then((_) async {
      if (_closed || native.disposed || expired()) return;
      await ready;
      final format = await _readFormat(native);
      final next = preferred!(format).normalized();
      final target = next.resolve();
      final hwdec = await _hwdec(target);
      final surfaced = await _surfaceAhead(native);
      var bound = false;
      await _locked(() async {
        if (_closed || native.disposed || expired()) return;
        _format = format;
        _fallback = false;
        _prepare(native, target, hwdec, surfaced: surfaced);
        bound = true;
        if (next != _selected) {
          _log.info(
            'Using ${next.label} for ${format?.label ?? 'this video format'}',
          );
        }
        _selected = next;
        _uncertain = false;
      });
      // Too late to go in before the decoder, so as any other surface.
      if (surfaced && !bound) _surfaceChanged();
      unawaited(
        _follow(native, _epoch).catchError((Object error, StackTrace stack) {
          _log.warning('Could not check the video output', error, stack);
        }),
      );
    });
    _commands = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  void _prepare(
    NativePlayer native,
    VideoNativeConfiguration target,
    String hwdec, {
    required bool surfaced,
  }) {
    final rendererChanged =
        _android != null && (_configured.vo != target.vo || _uncertain);
    _configured = target;
    _deinterlace(native, target);
    _set(native, 'hwdec', hwdec);
    if (rendererChanged || surfaced) {
      _detachedTrack = 'auto';
      _set(native, 'vo', 'null');
      _bindSurface(native, target.vo, resetTrack: true);
    }
  }

  Future<VideoFormat?> _readFormat(NativePlayer native) async {
    final track = await _videoTrack(native);
    if (track == null) return null;
    Future<String> read(String name) =>
        native.getProperty('track-list/$track/$name');
    return VideoFormat.of(
      await read('codec'),
      profile: await read('codec-profile'),
      releaseName: releaseName?.call(),
    );
  }

  /// Where the file's first real video track is in mpv's list.
  Future<int?> _videoTrack(NativePlayer native) async {
    final count =
        int.tryParse(await native.getProperty('track-list/count')) ?? 0;
    for (var i = 0; i < count; i++) {
      Future<String> read(String name) =>
          native.getProperty('track-list/$i/$name');
      if (await read('type') == 'video' && await read('albumart') != 'yes') {
        return i;
      }
    }
    return null;
  }

  /// Waits for the decoder mpv settles on, however long the stream takes to
  /// deliver a frame. That confirms HEVC's bit depth, and shows when Direct
  /// surface cannot play this video, which would leave sound without picture.
  /// On Android it then keeps watching, as a decoder can also stop partway and
  /// Direct surface has no software decoding to continue with.
  Future<void> _follow(NativePlayer native, int epoch) async {
    bool current() => !_closed && !native.disposed && _epoch == epoch;
    var started = false;
    while (current()) {
      await Future<void>.delayed(
        started
            ? const Duration(seconds: 1)
            : const Duration(milliseconds: 150),
      );
      if (!current()) return;
      if (_switching || (started && !_configured.isDirect)) continue;
      final decoder = await native.getProperty('hwdec-current');
      final refused =
          _configured.isDirect &&
          !_videoDetached &&
          (decoder.isEmpty
              ? await native.getProperty('vid') == 'no'
              : decoder != 'mediacodec');
      if ((decoder.isEmpty || started) && !refused) continue;
      final format = await _readFormat(native) ?? _format;
      if (!current()) return;
      if (format != _format) {
        final before = preferred!(_format).normalized();
        final confirmed = preferred!(format).normalized();
        _format = format;
        // A choice the viewer made meanwhile stands.
        if (before == _selected && confirmed != _selected) {
          await Future<void>.delayed(_OutputVerification._settled);
          if (!current()) return;
          _log.info('Video is ${format?.label}; using ${confirmed.label}');
          await apply(confirmed);
          started = true;
          continue;
        }
      }
      if (refused && !_switching) {
        _log.warning(
          'Direct surface ${started ? 'stopped playing' : 'cannot play'} '
          '${format?.label ?? 'this video'} '
          '(decoder: ${decoder.isEmpty ? 'none' : decoder}); using GPU for it',
        );
        try {
          await apply(
            const VideoCompatibility(renderer: VideoRendererMode.gpu),
            restore: false,
          );
        } finally {
          if (current()) _fallback = true;
        }
        return;
      }
      if (_android == null) return;
      started = true;
    }
  }
}
