part of 'video_compatibility.dart';

/// Android's texture surface can be replaced or resized independently of a
/// playback configuration request. Use the last configured output every time.
extension _AndroidSurface on VideoCompatibilityController {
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
