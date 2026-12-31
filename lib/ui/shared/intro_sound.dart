import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

/// The television intro's sound, played by the platform: the app's own player
/// is not up yet that early.
abstract final class IntroSound {
  static const _channel = MethodChannel('sentorr/intro');
  static final _log = Logger('sentorr.app');

  /// Completes as it begins, or at once when it cannot play.
  static Future<void> play() => _invoke('play');
  static Future<void> stop() => _invoke('stop');

  static Future<void> _invoke(String method) async {
    try {
      await _channel.invokeMethod<Object?>(method);
    } on Exception catch (error) {
      _log.info('Intro sound could not $method', error);
    }
  }
}
