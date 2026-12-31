part of 'video_compatibility.dart';

extension _Deinterlacing on VideoCompatibilityController {
  /// Sets mpv's `deinterlace` for [target]'s decoder. Off where the frames
  /// cannot be filtered: mpv would log an error for each and show it anyway.
  void _deinterlace(NativePlayer native, VideoNativeConfiguration target) {
    final chosen = deinterlacing?.call();
    if (chosen == null) return;
    final value = target.canDeinterlace ? chosen.mpv : Deinterlacing.off.mpv;
    try {
      _set(native, 'deinterlace', value);
    } on StateError catch (error) {
      _log.info('Could not set deinterlacing to $value: ${error.message}');
    }
  }
}
