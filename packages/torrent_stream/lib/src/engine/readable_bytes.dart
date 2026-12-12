import 'dart:math';

import 'package:libtorrent_dart/libtorrent_dart.dart';

/// [verified] bytes per file, less pieces whose disk writes are still
/// pending: libtorrent counts a piece once it hashes, which can precede the
/// write, so a file reported complete could still read short.
List<int> readableFileBytes(
  TorrentHandle handle,
  List<TorrentFileEntry> files,
  List<int> verified,
) {
  final pending = [
    for (final queued in handle.getDownloadQueue())
      if ((queued.writing != 0 || queued.finished != queued.blocksInPiece) &&
          handle.havePiece(queued.pieceIndex))
        queued.pieceIndex,
  ];
  if (pending.isEmpty) return verified;
  final bytes = [...verified];
  final length = handle.pieceLength;
  for (final piece in pending) {
    final start = piece * length, end = start + length;
    for (final f in files) {
      if (f.index >= bytes.length) continue;
      final int overlap = min(end, f.offset + f.size) - max(start, f.offset);
      if (overlap > 0) bytes[f.index] = max<int>(0, bytes[f.index] - overlap);
    }
  }
  return bytes;
}
