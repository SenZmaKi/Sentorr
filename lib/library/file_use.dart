import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../downloads/manager.dart';
import '../player/session.dart';
import '../sync/served_files.dart';
import 'models.dart';
import 'notifier.dart';

/// Why [entry]'s file must not be deleted yet, or null when nothing reads
/// it: the player plays the finished file, a stream of its torrent serves
/// that file from the same folder, or a paired device is reading it.
String? fileInUse(Ref ref, LibraryEntry entry) {
  if (ref.read(servedFilesProvider).serving(entry.path)) {
    return 'a paired device is reading it';
  }
  if (ref.read(playerSessionProvider)?.current?.id == entry.id) {
    final download = ref
        .read(downloadQueueProvider)
        .items
        .where((d) => d.id == entry.downloadId)
        .firstOrNull;
    if (offlineStateOf(entry, download) is Downloaded) return 'it is playing';
  }
  final hash = entry.infoHash.toLowerCase();
  for (final torrent in ref.read(downloadQueueProvider).torrents.torrents) {
    if (torrent.infoHash.toLowerCase() != hash ||
        !p.equals(torrent.savePath, entry.saveDirectory)) {
      continue;
    }
    if (torrent.streams.any((s) => s.file.index == entry.fileIndex)) {
      return 'a stream is reading it';
    }
  }
  return null;
}
