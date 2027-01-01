import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

bool _isAndroidTv = false;

/// Whether this is an Android TV; false until [detectAndroidTv] has run,
/// which startup does before the first frame.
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
  } on Exception catch (error) {
    Logger('sentorr.app').info('TV detection failed; assuming none', error);
    return false;
  }
}

/// Settles [isAndroidTv] for the first frame, which waits no longer than
/// this for it. The app also takes a later answer.
Future<void> settleAndroidTv({
  Duration patience = const Duration(milliseconds: 400),
}) => detectAndroidTv().timeout(
  patience,
  onTimeout: () {
    Logger('sentorr.app').info('TV detection is slow; starting without it');
    return false;
  },
);

/// What the viewer named this device in Android's settings, or its model.
Future<String?> androidDeviceName() async {
  try {
    final name = await const MethodChannel('sentorr/device')
        .invokeMethod<String>('name')
        .timeout(const Duration(seconds: 2));
    return name == null || name.trim().isEmpty ? null : name.trim();
  } on Exception catch (error) {
    Logger('sentorr.app').info('Could not read the device name', error);
    return null;
  }
}
