import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../app/services.dart';
import '../../imdb/images.dart';
import '../models.dart';

final _log = Logger('sentorr.player.media_session');

/// Reads an image's encoded bytes, from disk when the app has shown it.
final artworkBytesProvider = Provider<Future<Uint8List> Function(String url)>(
  (ref) => (url) async {
    final cache = ref.read(imageCacheProvider);
    try {
      return await (await cache.getSingleFile(url)).readAsBytes();
    } on Object {
      // Offline, another size of it may be there.
      for (final other in imdbImageRenditions(url)) {
        final file = (await cache.getFileFromCache(other))?.file;
        if (file != null) return file.readAsBytes();
      }
      rethrow;
    }
  },
);

/// The image of what plays, fetched once however often it is asked for.
class SessionArtwork {
  SessionArtwork(this._read, {required this._loaded});

  /// More than any lock screen shows of it.
  static const _width = 540.0;

  final Future<Uint8List> Function(String url) _read;
  final void Function() _loaded;
  String? _url;
  Uint8List? _bytes;

  /// Null until it is there, which [_loaded] tells of, or when it can't be.
  Uint8List? of(PlaybackItem item) {
    final image = item.artwork;
    final url = image == null ? null : imdbImageUrl(image.url, width: _width);
    if (url != _url) {
      _url = url;
      _bytes = null;
      if (url != null) unawaited(_fetch(url));
    }
    return _bytes;
  }

  Future<void> _fetch(String url) async {
    try {
      final bytes = await _read(url);
      if (url != _url) return;
      _bytes = bytes;
      _loaded();
    } on Object catch (error) {
      _log.info('Showing media controls without artwork: $error');
    }
  }
}
