import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/link/dispatcher.dart';
import 'package:sentorr/sync/link/hub.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link/socket_link.dart';
import 'package:sentorr/sync/link_layer.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/service.dart';

import '../harness.dart';

SocketHub hubOf(ProviderContainer c) => c.read(socketHubProvider);

SocketLink linkTo(ProviderContainer from, ProviderContainer to) =>
    hubOf(from).links[idOf(to)]! as SocketLink;

bool linked(ProviderContainer a, ProviderContainer b) =>
    hubOf(a).links.containsKey(idOf(b)) && hubOf(b).links.containsKey(idOf(a));

/// A device whose links nothing above listens to, so the test can.
Future<ProviderContainer> bareDevice(String name) => syncDevice(
  name,
  overrides: [
    linkLayerProvider.overrideWith(
      (ref) => LinkDispatcher(ref.watch(linkHubProvider), const []),
    ),
  ],
);

/// Two running [bareDevice]s, the one with the smaller id first.
Future<(ProviderContainer, ProviderContainer)> devicesById() async {
  final one = await bareDevice('One'), two = await bareDevice('Two');
  return idOf(one).compareTo(idOf(two)) < 0 ? (one, two) : (two, one);
}

/// Pairs [other] with [device] on [device]'s side only.
Future<void> trust(
  ProviderContainer device,
  ProviderContainer other, {
  DeviceAddress? address,
}) {
  final identity = other.read(devicesProvider).identity;
  return device
      .read(syncServiceProvider)
      .addPaired(
        PairedDevice(
          id: identity.id,
          name: identity.name,
          certificatePem: identity.certificatePem,
          pairedAt: DateTime(2026),
          address: address,
        ),
      );
}

Future<void> trustEachOther(ProviderContainer a, ProviderContainer b) =>
    Future.wait([
      trust(a, b, address: addressOf(b)),
      trust(b, a, address: addressOf(a)),
    ]);

/// Waits until neither end has changed its link for a while.
Future<void> settled(ProviderContainer a, ProviderContainer b) async {
  Object? ends() => (hubOf(a).links[idOf(b)], hubOf(b).links[idOf(a)]);
  var before = ends(), still = 0;
  for (var i = 0; i < 100 && still < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    still = ends() == before && linked(a, b) ? still + 1 : 0;
    before = ends();
  }
  expect(still, 10, reason: 'the link kept changing');
}

/// A cable to a device that can fail at one end only.
class Wire {
  Wire._(this._server);
  final ServerSocket _server;
  final _far = <Socket>[];
  bool _cut = false;

  DeviceAddress get address => (host: '127.0.0.1', port: _server.port);

  static Future<Wire> to(DeviceAddress device) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final wire = Wire._(server);
    addTearDown(server.close);
    server.listen((near) async {
      if (wire._cut) return near.destroy();
      addTearDown(near.destroy);
      final far = await Socket.connect(device.host, device.port);
      wire._far.add(far);
      near.listen(
        (data) => wire._cut ? null : far.add(data),
        onError: (_) {},
        onDone: far.destroy,
      );
      far.listen(
        (data) => wire._cut ? null : near.add(data),
        onError: (_) {},
        onDone: () => wire._cut ? null : near.destroy(),
      );
      near.done.ignore();
      far.done.ignore();
    });
    return wire;
  }

  /// The device at the far end sees the connection drop. The near one hears
  /// nothing, as when Wi-Fi goes.
  void cutFarSide() {
    _cut = true;
    for (final socket in _far) {
      socket.destroy();
    }
  }
}
