import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'models.dart';

final _log = Logger('sentorr.library.files');

final _hash = RegExp(r'^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64}|[A-Za-z2-7]{32})$');

/// Deletes [entry]'s file and saved subtitles, its torrent's resume state once no entry of
/// [others] shares it, and the folders it leaves empty below [root].
Future<void> deleteLibraryFile(
  LibraryEntry entry, {
  required Iterable<LibraryEntry> others,
  required String root,
}) async {
  final file = File(entry.path);
  try {
    if (await file.exists()) await file.delete();
    for (final name in entry.subtitles ?? const <String>[]) {
      // Only ever a file beside the video, whatever the record says.
      if (p.basename(name) != name || p.extension(name) != '.srt') continue;
      final subtitle = File(p.join(file.parent.path, name));
      if (await subtitle.exists()) await subtitle.delete();
    }
    final directory = entry.item.series == null
        ? file.parent.path
        : file.parent.parent.path;
    // Resume state belongs to the torrent, so other episodes still need
    // it. A hash that isn't one, e.g. from a paired device, names no file.
    if (_hash.hasMatch(entry.infoHash) &&
        !others.any(
          (other) =>
              other.id != entry.id &&
              other.infoHash == entry.infoHash &&
              p.isWithin(directory, other.path),
        )) {
      final resume = File(p.join(directory, '.${entry.infoHash}.resume'));
      if (await resume.exists()) await resume.delete();
    }
    // Season and title folders go once nothing else is in them.
    var folder = file.parent;
    final top = p.normalize(root);
    while (p.isWithin(top, folder.path) &&
        await folder.exists() &&
        await folder.list().isEmpty) {
      await folder.delete();
      folder = folder.parent;
    }
  } on FileSystemException {
    _log.warning('Could not delete ${entry.path}');
    rethrow;
  }
}
