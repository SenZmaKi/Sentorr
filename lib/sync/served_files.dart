import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Files paired devices are reading from this one right now, so deleting
/// one waits until they finish rather than cutting them off.
class ServedFiles {
  final _readers = <String, int>{};

  /// Every file sync serves; the server has no provider scope of its own.
  static final shared = ServedFiles();

  /// Whether a device is reading [path].
  bool serving(String path) => _readers.containsKey(_key(path));

  /// Counts [path] as read until [send] finishes.
  Future<T> during<T>(String path, Future<T> Function() send) async {
    final key = _key(path);
    _readers.update(key, (n) => n + 1, ifAbsent: () => 1);
    try {
      return await send();
    } finally {
      final left = _readers[key]! - 1;
      left == 0 ? _readers.remove(key) : _readers[key] = left;
    }
  }

  static String _key(String path) => p.canonicalize(path);
}

final servedFilesProvider = Provider<ServedFiles>((ref) => ServedFiles.shared);
