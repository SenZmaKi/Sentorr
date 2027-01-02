part of 'video_compatibility.dart';

/// Android's texture surface can be replaced or resized independently of a
/// playback configuration request. Use the last configured output every time.
extension _AndroidSurface on VideoCompatibilityController {
  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');

  /// How long a video waits for its surface before loading without one.
  static const _aheadPatience = Duration(seconds: 1);

  /// MediaKit makes the surface once a decoded frame says how large the video
  /// is, so the first frame has to be decoded without one. Where that fails,
  /// mpv drops the video for good: no frame, so no surface, and sound alone.
  /// The size the file declares is known before any decoder starts. False when
  /// there has been a surface already, or the file does not say.
  Future<bool> _requestSurface(NativePlayer native) async {
    final surface = _android;
    if (surface == null ||
        surface.rect.value != null ||
        (surface.wid.value ?? 0) != 0) {
      return false;
    }
    final track = await _videoTrack(native);
    if (track == null) return false;
    Future<int> read(String name) async =>
        int.tryParse(await native.getProperty('track-list/$track/$name')) ?? 0;
    final width = await read('demux-w'), height = await read('demux-h');
    if (width <= 0 || height <= 0) {
      _log.info('The file does not say how large its video is');
      return false;
    }
    final sideways = await read('demux-rotation') % 180 != 0;
    try {
      await _channel.invokeMethod<void>('VideoOutputManager.SetSurfaceSize', {
        'handle': '${await player.handle}',
        'width': '${sideways ? height : width}',
        'height': '${sideways ? width : height}',
      });
      return true;
    } on PlatformException catch (error) {
      _log.warning('Could not make the video surface ahead', error);
      return false;
    }
  }

  /// Has the first surface made before a decoder starts. True once it is
  /// there, for the caller to bind: the usual listener would also seek, which
  /// a file still loading must not.
  Future<bool> _surfaceAhead(NativePlayer native) async {
    _awaitingSurface = true;
    try {
      if (!await _requestSurface(native)) return false;
      final clock = Stopwatch()..start();
      while (!_closed && (_android!.wid.value ?? 0) == 0) {
        if (clock.elapsed > _aheadPatience) {
          _log.info('No video surface yet; loading without it');
          return false;
        }
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
      return !_closed;
    } finally {
      _awaitingSurface = false;
    }
  }

  Future<void> _reattachSurface(
    NativePlayer native,
    AndroidVideoController surface,
  ) => _locked(() async {
    if (_closed || native.disposed) return;
    final position = player.state.position;
    final output = _configured.vo;
    final track = await native.getProperty('vid');
    if (track.isNotEmpty && track != 'no') _detachedTrack = track;
    _set(native, 'vo', 'null');
    final resetTrack =
        output == VideoNativeConfiguration.directSurface || _videoDetached;
    if (resetTrack) _set(native, 'vid', 'no');
    _bindSurface(native, output, resetTrack: resetTrack);
    if ((surface.wid.value ?? 0) != 0 &&
        player.state.playlist.medias.isNotEmpty) {
      await native.seek(position, synchronized: false);
    }
  });

  void _bindSurface(
    NativePlayer native,
    String vo, {
    required bool resetTrack,
  }) {
    final surface = _android!;
    final wid = surface.wid.value ?? 0;
    final size = surface.rect.value;
    _set(
      native,
      'android-surface-size',
      '${size?.width.toInt() ?? 1}x${size?.height.toInt() ?? 1}',
    );
    _set(native, 'wid', '$wid');
    _set(native, 'vo', wid == 0 ? 'null' : vo);
    if (resetTrack) {
      _videoDetached = wid == 0 && _currentMedia != null;
      _set(native, 'vid', _videoDetached ? 'no' : _detachedTrack);
    }
  }
}
