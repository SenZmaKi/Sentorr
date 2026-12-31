import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/identity.dart';
import 'package:sentorr/sync/link/clock_offset.dart';
import 'package:sentorr/sync/link/dial.dart';
import 'package:sentorr/sync/link/hello.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link/socket_link.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/service.dart';

import '../harness.dart';
import 'link_harness.dart';

/// A bare connection to [host] from the paired [device] that says only what
/// the test does. It answers no pings.
Future<(WebSocket, String)> bare(
  ProviderContainer host, [
  DeviceIdentity? device,
]) async {
  final identity = device ?? DeviceIdentity.generate('Bare');
  await host
      .read(syncServiceProvider)
      .addPaired(
        PairedDevice(
          id: identity.id,
          name: identity.name,
          certificatePem: identity.certificatePem,
          pairedAt: DateTime(2026),
        ),
      );
  final socket = await LinkDial(
    addressOf(host),
    identity: identity,
    fingerprint: host.read(devicesProvider).identity.fingerprint,
    port: 1,
  ).connect();
  return (socket, identity.id);
}

String hello(String id, {int protocol = linkProtocol, int turn = 1}) =>
    jsonEncode({
      'type': 'hello',
      'protocol': protocol,
      'device': id,
      'capabilities': ['play', 'levitate'],
      'run': 'r',
      'turn': turn,
    });

void main() {
  test('what cannot be understood does not cost the link', () async {
    final host = await syncDevice('Host');
    final (socket, id) = await bare(host);
    socket
      ..listen((_) {})
      ..add(hello(id));
    await until(() => hubOf(host).links.containsKey(id));
    final link = hubOf(host).links[id]!;
    expect(link.capabilities, {LinkCapability.play});
    socket
      ..add('{not json')
      ..add('[]')
      ..add([1, 2, 3])
      ..add('{"type":"ping"}')
      ..add('{"type":"command","id":7}')
      ..add('{"type":"from-the-future"}')
      ..add(jsonEncode(const LiveRequest('session').toJson()));
    expect((await link.messages.first as LiveRequest).topic, 'session');
    expect(link.isOpen, isTrue);
  });

  test('another protocol is told why it was turned away', () async {
    final host = await syncDevice('Host');
    final (socket, id) = await bare(host);
    socket.add(hello(id, protocol: linkProtocol + 1));
    await socket.drain<void>();
    expect(socket.closeCode, LinkClose.mismatch);
    expect(socket.closeReason, contains('update both'));
    expect(hubOf(host).links, isEmpty);
  });

  test('a choice overtaken on the way does not undo the later one', () async {
    final host = await syncDevice('Host');
    final any = DeviceIdentity.generate('Bare');
    // The smallest id, so it is the one that picks.
    final picker = DeviceIdentity(
      id: '0',
      name: any.name,
      certificatePem: any.certificatePem,
      privateKeyPem: any.privateKeyPem,
    );
    final (earlier, id) = await bare(host, picker);
    final (later, _) = await bare(host, picker);
    later
      ..listen((_) {})
      ..add(hello(id, turn: 2));
    await until(() => hubOf(host).links.containsKey(id));
    final link = hubOf(host).links[id]!;
    earlier.add(hello(id));
    await earlier.drain<void>();
    expect(earlier.closeCode, LinkClose.duplicate);
    expect(hubOf(host).links[id], link);
    expect(link.isOpen, isTrue);
  });

  test('an oversized message is refused and never sent', () async {
    final host = await syncDevice('Host');
    final (socket, id) = await bare(host);
    socket
      ..listen((_) {})
      ..add(hello(id));
    await until(() => hubOf(host).links.containsKey(id));
    final link = hubOf(host).links[id]!;
    final large = LiveRequest('x' * maxLinkMessage);
    link.send(large);
    expect(link.isOpen, isTrue);
    socket.add(jsonEncode(large.toJson()));
    await link.closed.timeout(const Duration(seconds: 3));
    expect(await link.messages.isEmpty, isTrue);
  });

  test('a device that stops answering loses its link', () async {
    final host = await syncDevice('Host');
    final (socket, id) = await bare(host);
    socket
      ..listen((_) {})
      ..add(hello(id));
    await until(() => hubOf(host).links.containsKey(id));
    final link = hubOf(host).links[id]! as SocketLink;
    expect(
      await link.check(within: const Duration(milliseconds: 200)),
      isFalse,
    );
    expect(hubOf(host).links, isEmpty);
  });

  test('the clock offset follows the quickest answer, and a sleep', () {
    Duration ms(int value) => Duration(milliseconds: value);
    final offset = ClockOffset()
      ..add(sent: ms(0), received: ms(10), there: ms(1005))
      // Slow on the way back only, so it is out by 40 ms.
      ..add(sent: ms(20), received: ms(120), there: ms(1030));
    expect(offset.value, ms(1000));
    // The other device slept for ten seconds, its clock with it.
    offset.add(sent: ms(20000), received: ms(20050), there: ms(11025));
    expect(offset.value, ms(-9000));
  });
}
