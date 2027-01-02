import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../shared/android_tv.dart';
import '../../shared/net/mobile_data.dart';
import '../devices.dart';
import '../identity.dart';
import '../models.dart';
import '../server_routes.dart';
import '../service.dart';
import 'dial.dart';
import 'hello.dart';
import 'link.dart';
import 'redial.dart';
import 'socket_link.dart';

final _log = Logger('sentorr.sync.link');

final socketHubProvider = Provider<SocketHub>((ref) {
  final hub = SocketHub(ref);
  ref.onDispose(hub.close);
  return hub;
});

/// What this device offers the others.
final linkCapabilitiesProvider = Provider<Set<LinkCapability>>(
  (ref) => {
    LinkCapability.play,
    LinkCapability.control,
    LinkCapability.store,
    if (!isAndroidTv) LinkCapability.type,
  },
);

/// Keeps one WebSocket with every paired device in reach. Both ends dial, so
/// a pair can have two connections for a moment. The device with the smaller
/// id picks: the one it dialled itself, unless that one is dead.
class SocketHub implements LinkHub {
  SocketHub(this._ref);
  final Ref _ref;

  static const _helloWithin = Duration(seconds: 5);

  /// How long an open link has to prove itself when the other device dials
  /// again. Losing a live one costs only a reconnect.
  static const _probe = Duration(seconds: 1);

  /// The same after waking or changing networks, when Wi-Fi is still slow.
  static const _recheck = Duration(seconds: 3);

  final _clock = Stopwatch()..start();
  final _links = <String, SocketLink>{};

  /// Connected, but not yet the link with its device.
  final _arriving = <SocketLink>{};
  final _redialers = <String, Redialer>{};
  final _opened = StreamController<PeerLink>.broadcast();
  final _run = '${Random.secure().nextInt(1 << 32)}';
  int _turn = 0;
  late DeviceIdentity _me;
  late int _port;
  bool _running = false, _closing = false;

  @override
  late final Map<String, PeerLink> links = UnmodifiableMapView(_links);
  @override
  Stream<PeerLink> get opened => _opened.stream;
  @override
  Duration get now => _clock.elapsed;

  /// Dials every paired device, and accepts them on [port].
  void start({required int port}) {
    if (_running || _closing) return;
    _running = true;
    _port = port;
    _me = _ref.read(devicesProvider).identity;
    _ref.listen(devicesProvider, _onDevices, fireImmediately: true);
    _ref.listen(nearbyDevicesProvider, _onNearby);
    _ref.listen(connectionKindsProvider, (was, now) {
      if (was?.value == null || !now.hasValue) return;
      final kinds = now.value!.toSet();
      if (setEquals(was!.value!.toSet(), kinds)) return;
      if (kinds.any((k) => k != ConnectivityResult.none)) {
        wake('the network changed');
      }
    });
  }

  /// Links may have died unnoticed: checks each, and dials the missing now.
  /// [probably] when they likely have, so as not to wait long for one.
  void wake(String why, {bool probably = false}) {
    if (!_running || _closing) return;
    _log.fine('Checking links: $why');
    for (final link in [..._links.values]) {
      unawaited(link.check(within: probably ? _probe : _recheck));
    }
    for (final redialer in _redialers.values) {
      redialer.now(restart: true);
    }
  }

  void _onDevices(DevicesState? was, DevicesState now) {
    if (_closing) return;
    for (final id in [..._redialers.keys]) {
      if (now.byId(id) == null) _redialers.remove(id)!.stop();
    }
    for (final link in [..._links.values, ..._arriving]) {
      if (_isPaired(link.device)) continue;
      unawaited(
        link.close(code: LinkClose.unpaired, reason: 'No longer paired'),
      );
    }
    for (final device in now.paired) {
      final before = was?.byId(device.id);
      if (before?.certificatePem == device.certificatePem &&
          before?.address == device.address) {
        continue;
      }
      _redialer(device.id).now();
    }
  }

  void _onNearby(
    Map<String, NearbyDevice>? was,
    Map<String, NearbyDevice> now,
  ) {
    if (_closing) return;
    for (final MapEntry(key: id, value: found) in now.entries) {
      if (was?[id]?.address == found.address) continue;
      // It may have restarted, or moved to another network.
      unawaited(_links[id]?.check(within: _recheck));
      _redialers[id]?.now();
    }
  }

  Redialer _redialer(String id) => _redialers.putIfAbsent(
    id,
    () => Redialer(
      name: () => _ref.read(devicesProvider).byId(id)?.name ?? id,
      addresses: () => {
        ?_ref.read(nearbyDevicesProvider)[id]?.address,
        ?_ref.read(devicesProvider).byId(id)?.address,
      }.toList(),
      linked: () => _links.containsKey(id),
      dial: (to) => LinkDial(
        to,
        identity: _me,
        fingerprint: _ref.read(devicesProvider).byId(id)!.fingerprint,
        port: _port,
      ),
      settle: (dial) => _dialled(id, dial),
    ),
  );

  Future<void> _dialled(String id, LinkDial dial) async {
    final device = _ref.read(devicesProvider).byId(id)!;
    final link = _link(await dial.connect(), device, dialledHere: true);
    await _settle(link);
    if (_links[id] != link || device.address == dial.to) return;
    try {
      await _ref
          .read(devicesProvider.notifier)
          .update(id, (d) => d.copyWith(address: dial.to));
    } catch (error) {
      _log.warning('Could not save where ${device.name} was reached', error);
    }
  }

  /// Takes over [request] from [device], whose certificate was checked.
  Future<void> accept(HttpRequest request, PairedDevice device) async {
    if (!_running || _closing) {
      throw const SyncRefusal('Not ready', status: 503);
    }
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      throw const SyncRefusal('Expected a WebSocket', status: 400);
    }
    final socket = await WebSocketTransformer.upgrade(
      request,
      compression: CompressionOptions.compressionOff,
      maxPayloadLength: maxLinkMessage,
    );
    try {
      await _settle(_link(socket, device, dialledHere: false));
    } on LinkRefused catch (refused) {
      _log.info('No link from ${device.name}: $refused');
    }
  }

  SocketLink _link(
    WebSocket socket,
    PairedDevice device, {
    required bool dialledHere,
  }) => SocketLink(
    socket,
    device: device,
    dialledHere: dialledHere,
    now: () => now,
    authorized: () => _isPaired(device),
  );

  bool _isPaired(PairedDevice device) =>
      !_closing &&
      _ref.mounted &&
      _ref.read(devicesProvider).byId(device.id)?.certificatePem ==
          device.certificatePem;

  LinkHello _hello() => LinkHello(
    deviceId: _me.id,
    capabilities: _ref.read(linkCapabilitiesProvider),
    run: _run,
    turn: ++_turn,
  );

  /// Exchanges hellos and makes [link] the one with its device, or throws
  /// [LinkRefused].
  Future<void> _settle(SocketLink link) async {
    _arriving.add(link);
    // A socket that opened as the hub closed or its device was unpaired.
    if (!_isPaired(link.device)) {
      unawaited(
        link.close(code: LinkClose.unpaired, reason: 'No longer paired'),
      );
    }
    final overdue = Timer(
      _helloWithin,
      () => link.close(code: LinkClose.hello, reason: 'No hello in time'),
    );
    try {
      final picks = _me.id.compareTo(link.deviceId) < 0;
      if (!picks) link.greet(_hello());
      final hello = await link.greeting;
      overdue.cancel();
      if (picks) await _pick(link);
      // Nothing below waits, so what was decided still holds.
      if (!link.isOpen) throw const LinkRefused('Closed while connecting');
      final current = _links[link.deviceId];
      if (!picks && current != null && hello.isBefore(current.hello)) {
        _refuse(link);
      }
      if (picks) link.greet(_hello());
      _adopt(link, replacing: current);
    } finally {
      overdue.cancel();
      _arriving.remove(link);
    }
  }

  /// Returns once [link] should replace whatever there is; throws if not.
  Future<void> _pick(SocketLink link) async {
    while (link.isOpen) {
      final current = _links[link.deviceId];
      // Dialling again on the same side means that side lost the last one.
      if (current == null || link.dialledHere || !current.dialledHere) return;
      // Either both dialled, or it lost this link and we have not noticed.
      if (await current.check(within: _probe)) _refuse(link);
    }
  }

  Never _refuse(SocketLink link) {
    unawaited(link.close(code: LinkClose.duplicate, reason: 'Already linked'));
    throw const LinkRefused('Already linked');
  }

  void _adopt(SocketLink link, {SocketLink? replacing}) {
    final id = link.deviceId;
    // Out of the map first, so its closing does not start a redial.
    _links.remove(id);
    if (replacing != null) {
      unawaited(replacing.close(code: LinkClose.duplicate, reason: 'Replaced'));
    }
    _links[id] = link;
    final since = now;
    link.open(() {
      if (_links[id] != link) return;
      _links.remove(id);
      if (!_closing) _redialers[id]?.lost(after: now - since);
    });
    _redialers[id]?.connected();
    _log.info(
      'Linked with ${link.device.name}, dialled '
      '${link.dialledHere ? 'here' : 'there'}',
    );
    _opened.add(link);
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    for (final redialer in _redialers.values) {
      redialer.stop();
    }
    for (final link in [..._links.values, ..._arriving]) {
      unawaited(link.close(code: LinkClose.leaving, reason: 'Sentorr closed'));
    }
    await _opened.close();
  }
}
