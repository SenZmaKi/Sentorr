import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Journal only files created by streaming inside persistent download storage.
/// Whole-folder deletion could erase other episodes the viewer saved.
class StreamFiles {
  StreamFiles(this.directory, this.hash);
  final String Function() directory;
  final String hash;
  Future<void> _tail = Future.value();

  File get _journal => File(p.join(directory(), '.$hash.stream-files.json'));

  Future<Map<int, String>> _read() async {
    if (!await _journal.exists()) return {};
    final String text;
    try {
      text = await _journal.readAsString();
    } on FileSystemException {
      if (!await _journal.exists()) return {};
      rethrow;
    }
    final data = jsonDecode(text) as Map;
    return data.map(
      (key, value) => MapEntry(int.parse(key as String), value as String),
    );
  }

  Future<void> _write(Map<int, String> files) async {
    if (files.isEmpty) {
      if (await _journal.exists()) await _journal.delete();
      return;
    }
    final temp = File('${_journal.path}.tmp');
    await temp.writeAsString(
      jsonEncode({for (final e in files.entries) '${e.key}': e.value}),
      flush: true,
    );
    await temp.rename(_journal.path);
  }

  /// Existing download files stay owned by the viewer. [moved] identifies
  /// streamed files explicitly promoted from temporary/cache storage.
  Future<void> record(int index, String path, {bool moved = false}) =>
      _serial(() async {
        final file = _file(path);
        final files = await _read();
        if (!moved && !files.containsKey(index) && await file.exists()) return;
        files[index] = path;
        await _write(files);
      });

  /// A download claims its selected files, including paused downloads.
  Future<void> keep(Set<int> indices) => _serial(() async {
    final files = await _read();
    files.removeWhere((index, _) => indices.contains(index));
    await _write(files);
  });

  /// Persistent ownership survives native torrent release and process restarts.
  Future<Map<int, String>> paths() => _tail.then((_) => _read());

  Future<int> size() async {
    var bytes = 0;
    for (final relative in (await paths()).values) {
      final file = _file(relative);
      try {
        if (await file.exists()) bytes += await file.length();
      } on FileSystemException {
        // Ownership can transfer or eviction finish while measuring.
      }
    }
    return bytes;
  }

  /// The cache calls this only for eviction/clear, once no native owners remain.
  Future<void> clean({required Future<void> Function() invalidate}) =>
      _serial(() async {
        final files = await _read();
        if (files.isEmpty) return;
        await invalidate();
        for (final entry in files.entries.toList()) {
          final file = _file(entry.value);
          if (await file.exists()) await file.delete();
          files.remove(entry.key);
          await _write(files);
          var folder = file.parent;
          while (p.isWithin(directory(), folder.path) &&
              await folder.exists() &&
              await folder.list().isEmpty) {
            await folder.delete();
            folder = folder.parent;
          }
        }
      });

  File _file(String relative) {
    final root = p.normalize(p.absolute(directory()));
    final path = p.normalize(p.join(root, relative));
    if (p.isAbsolute(relative) || !p.isWithin(root, path)) {
      throw ArgumentError('Stream files must stay inside torrent storage');
    }
    return File(path);
  }

  Future<void> _serial(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Eviction is serialized against native adds by the engine when it is running.
Future<void> evictSharedStreamFiles(String hash, String directory) async {
  await StreamFiles(() => directory, hash).clean(
    invalidate: () async {
      for (final suffix in ['resume']) {
        final file = File(p.join(directory, '.$hash.$suffix'));
        if (await file.exists()) await file.delete();
      }
    },
  );
}
