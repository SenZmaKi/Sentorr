import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool _isAndroidTv = false;

/// Whether this is an Android TV; false until [detectAndroidTv] has run,
/// which the app does as it starts.
bool get isAndroidTv => _isAndroidTv;

@visibleForTesting
set isAndroidTv(bool value) => _isAndroidTv = value;

/// Native device mode, rather than screen width (a tablet can be just as wide).
Future<bool> detectAndroidTv() async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return _isAndroidTv =
        await const MethodChannel('sentorr/device')
            .invokeMethod<bool>('isTv') ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}
