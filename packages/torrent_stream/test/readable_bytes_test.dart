import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/src/engine/readable_bytes.dart';

import 'read_support.dart';

class _QueueHandle extends TestHandle {
  _QueueHandle() : super(pieceLength: 10);
  List<PartialPieceInfo> queue = [];
  final have = <int>{};
  @override
  bool havePiece(int piece) => have.contains(piece);
  @override
  List<PartialPieceInfo> getDownloadQueue() => queue;
}

void main() {
  const files = [
    TorrentFileEntry(index: 0, size: 15, offset: 0, flags: 0, path: 'a.mkv'),
    TorrentFileEntry(index: 1, size: 5, offset: 15, flags: 0, path: 'a.srt'),
  ];

  test('a verified piece still being written does not count yet', () {
    final handle = _QueueHandle()..have.addAll({0, 1});
    handle.queue = [
      const PartialPieceInfo(
        pieceIndex: 1,
        blocksInPiece: 1,
        finished: 0,
        writing: 1,
        requested: 0,
      ),
    ];
    expect(readableFileBytes(handle, files, [15, 5]), [10, 0]);
    handle.queue = [];
    expect(readableFileBytes(handle, files, [15, 5]), [15, 5]);
  });

  test('pieces not yet verified are already excluded', () {
    final handle = _QueueHandle()..have.add(0);
    handle.queue = [
      const PartialPieceInfo(
        pieceIndex: 1,
        blocksInPiece: 2,
        finished: 1,
        writing: 0,
        requested: 1,
      ),
    ];
    expect(readableFileBytes(handle, files, [10, 0]), [10, 0]);
  });
}
