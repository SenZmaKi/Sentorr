part of 'video_compatibility.dart';

extension HeldFrame on VideoCompatibilityController {
  /// Whether mpv is done opening or seeking and its real output, not the empty
  /// one Android starts with, has the frame. [NativePlayer] alone can tell.
  Future<bool> holdsFrame() async {
    final native = player.platform;
    if (_closed || _switching || native is! NativePlayer || native.disposed) {
      return false;
    }
    // A change that failed can leave an output that shows nothing.
    if (_uncertain) return false;
    return await _showing(native, _configured) &&
        await native.getProperty('seeking') == 'no';
  }
}

/// Reads back what mpv is really doing after a configuration change.
extension _OutputVerification on VideoCompatibilityController {
  Future<bool> _showing(
    NativePlayer native,
    VideoNativeConfiguration config,
  ) async =>
      await native.getProperty('current-vo') == config.vo &&
      (int.tryParse(await native.getProperty('video-out-params/w')) ?? 0) > 0;

  /// How long a new output must hold before it counts as working. Changing the
  /// decoder again straight after mpv first reports it can leave the video in
  /// software (seen on macOS going from VideoToolbox to its copying mode).
  static const _settled = Duration(milliseconds: 700);

  /// How long a stream may take to deliver what the first frame needs.
  static const _patience = Duration(minutes: 2);

  /// Whether mpv still seeks or loads, so a working output would show nothing
  /// either. It leaves a video it cannot decode without waiting.
  Future<bool> _starved(NativePlayer native) async =>
      await native.getProperty('seeking') == 'yes' &&
      await native.getProperty('vid') != 'no';

  /// Verify driver initialization for an already-open video. Merely setting
  /// an mpv option does not prove a native video output was established.
  Future<void> _verifyOutput(
    NativePlayer native,
    VideoNativeConfiguration config,
    String requested,
    Media media,
  ) async {
    final epoch = _epoch;
    final deadline = Stopwatch()..start(), waited = Stopwatch()..start();
    String vo = '', decoder = '';
    Duration? since;
    while (deadline.elapsed < const Duration(seconds: 5)) {
      if (_closed || native.disposed) {
        throw StateError('The video player is closed');
      }
      // A concurrently opened episode will inherit the new configuration.
      if (_currentMedia != media || _epoch != epoch) return;
      vo = await native.getProperty('current-vo');
      final showing = await _showing(native, config);
      decoder = await native.getProperty('hwdec-current');
      final decoderMatches = switch (requested) {
        'auto' || 'auto-safe' => decoder.isNotEmpty,
        'auto-copy' => decoder.endsWith('-copy'),
        _ => decoder == requested,
      };
      if (showing && decoderMatches) {
        since ??= deadline.elapsed;
        if (deadline.elapsed - since >= _settled) {
          _log.info('Video output initialized: $vo, decoder $decoder');
          return;
        }
      } else {
        since = null;
        if (waited.elapsed < _patience && await _starved(native)) {
          deadline.reset();
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError(
      'Video output ${config.vo} / $requested did not initialize '
      '(active: ${vo.isEmpty ? 'none' : vo} / ${decoder.isEmpty ? 'none' : decoder})',
    );
  }
}
