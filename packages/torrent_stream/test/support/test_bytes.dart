import 'dart:async';
import 'dart:typed_data';
import 'package:torrent_stream/src/engine/byte_source.dart';
import 'package:torrent_stream/src/engine/cancellation.dart';

class TestBytes implements ByteSource {
  TestBytes({int length = 200123})
    : data = Uint8List.fromList(List.generate(length, (i) => i % 251));
  final Uint8List data;
  int? blockAfterReads;
  bool blocked = false;
  int reads = 0;
  int releases = 0;
  @override
  String get name => 'fixture.mp4';
  @override
  int get length => data.length;
  @override
  Future<Uint8List> read(
    int offset,
    int count,
    Cancellation cancellation,
  ) async {
    reads++;
    if (blocked || (blockAfterReads != null && reads > blockAfterReads!)) {
      await cancellation.wait(Completer<void>().future);
    }
    return data.sublist(offset, offset + count);
  }

  @override
  void release(Cancellation cancellation) {
    releases++;
  }
}
