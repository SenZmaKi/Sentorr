import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool? _cachedIsTv;

/// Synchronous last-known Android TV state after [detectAndroidTv] completes
/// at app startup.
bool get isAndroidTvCached => _cachedIsTv ?? false;

/// Native device mode, rather than screen width (a tablet can be just as wide).
Future<bool> detectAndroidTv() async {
  if (_cachedIsTv case final cached?) return cached;
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    final tv =
        await const MethodChannel('sentorr/device')
            .invokeMethod<bool>('isTv') ??
        false;
    _cachedIsTv = tv;
    return tv;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
