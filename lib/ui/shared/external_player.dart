import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

final _log = Logger('sentorr.external_player');

/// Whether this platform can hand a stream URL to an external video player.
bool get supportsExternalPlayer =>
    defaultTargetPlatform == TargetPlatform.android;

/// Opens [url] in an Android video player chooser (e.g. VLC, Nova, MX Player).
/// Returns `true` if the chooser was launched.
Future<bool> openInExternalPlayer(String url, {String? title}) async {
  if (!supportsExternalPlayer) return false;
  try {
    final launched = await const MethodChannel('sentorr/external_player')
        .invokeMethod<bool>('openStream', {
          'url': url,
          if (title != null && title.isNotEmpty) 'title': title,
        });
    return launched ?? false;
  } on PlatformException catch (error) {
    _log.warning('Could not open external player: ${error.message}');
    return false;
  } on MissingPluginException {
    _log.info('External player channel unavailable on this platform');
    return false;
  }
}
