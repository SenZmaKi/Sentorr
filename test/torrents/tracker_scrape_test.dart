import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sentorr/torrents/tracker_scrape.dart';
import 'package:test/test.dart';

/// A tracker counting `hash's last byte` seeders for every hash.
class _Tracker {
  _Tracker(this.socket, {this.dropFirst = 0, this.refuse = false}) {
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null) return;
      if (dropFirst-- > 0) return;
      final data = ByteData.sublistView(packet.data);
      final action = data.getUint32(8), transaction = data.getUint32(12);
      final hashes = (packet.data.length - 16) ~/ 20;
      final reply = action == 0 ? ByteData(16) : ByteData(8 + 12 * hashes);
      reply
        ..setUint32(0, refuse ? 3 : action)
        ..setUint32(4, transaction);
      if (action == 2) {
        batches.add(hashes);
        for (var i = 0; i < hashes; i++) {
          reply.setUint32(8 + 12 * i, packet.data[16 + 20 * i + 19]);
        }
      }
      socket.send(reply.buffer.asUint8List(), packet.address, packet.port);
    });
  }
  final RawDatagramSocket socket;
  final bool refuse;
  int dropFirst;
  final batches = <int>[];
  Uri get uri => Uri.parse('udp://127.0.0.1:${socket.port}/announce');
}

void main() {
  late RawDatagramSocket socket;
  setUp(() async {
    socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  });
  tearDown(() => socket.close());
  String hash(int n) => n.toRadixString(16).padLeft(40, '0');

  test('counts come back per hash, split into packet-sized batches', () async {
    final tracker = _Tracker(socket);
    final hashes = [for (var i = 1; i <= 80; i++) hash(i)];
    final counts = await scrapeSeeders(tracker.uri, hashes);
    expect(tracker.batches, [70, 10]);
    expect(counts[hash(7)], 7);
    expect(counts[hash(80)], 80);
  });

  test('a lost packet is asked for again', () async {
    final tracker = _Tracker(socket, dropFirst: 1);
    expect(await scrapeSeeders(tracker.uri, [hash(5)]), {hash(5): 5});
  });

  test('a refusal and silence both fail', () async {
    final refusing = _Tracker(socket, refuse: true);
    await expectLater(
      scrapeSeeders(refusing.uri, [hash(1)]),
      throwsA(isA<SocketException>()),
    );
    final silent = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(silent.close);
    await expectLater(
      scrapeSeeders(Uri.parse('udp://127.0.0.1:${silent.port}'), [
        hash(1),
      ], timeout: const Duration(milliseconds: 100)),
      throwsA(isA<TimeoutException>()),
    );
  });
}
