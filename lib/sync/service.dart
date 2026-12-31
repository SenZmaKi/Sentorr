import 'dart:async';
import 'dart:io';

import '../shared/cleanup.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'client.dart';
import 'continuity/host.dart';
import 'devices.dart';
import 'discovery.dart';
import 'file_version.dart';
import 'identity.dart';
import 'link/hub.dart';
import 'link_layer.dart';
import 'media_proxy.dart';
import 'models.dart';
import 'pairing.dart';
import 'peer_subtitles.dart';
import 'peers.dart';
import 'places.dart';
import 'server.dart';
import 'session/session_host.dart';
import 'session/this_device.dart';
import 'shared_library.dart';
import 'shared_streams.dart';
import 'buffered_media.dart';

final _log = Logger('sentorr.sync');

final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(ref);
  ref.onDispose(service.close);
  return service;
});

/// Sentorrs found on the local network, by device id.
final nearbyDevicesProvider =
    NotifierProvider<NearbyDevicesNotifier, Map<String, NearbyDevice>>(
      NearbyDevicesNotifier.new,
    );

class NearbyDevicesNotifier extends Notifier<Map<String, NearbyDevice>> {
  @override
  Map<String, NearbyDevice> build() => const {};

  void set(Map<String, NearbyDevice> nearby) => state = nearby;
}

/// The device's place on the local network: the HTTPS server paired
/// devices sync and stream from, the client that reaches theirs, mDNS, and
/// the loopback proxy the player streams their files through.
class SyncService
    implements
        SyncRoutes,
        BufferedSyncRoutes,
        SubtitleRoutes,
        UnpairRoutes,
        LinkRoutes,
        BoundPairingRoutes,
        ContinuityRoutes,
        ContinuityCaptionRoutes {
  SyncService(this._ref);
  final Ref _ref;

  late final SyncServer server = SyncServer(_identity, this);
  late final PeerClient client = PeerClient(_identity, port: () => server.port);
  late final MediaProxy proxy = MediaProxy(
    client,
    (id) => _ref.read(peersProvider.notifier).route(id),
  );
  late final _buffered = BufferedMedia(
    (id) => _ref.read(sharedStreamsProvider)[id],
    restore: (id, hash) => _ref.read(cachedStreamRestoreProvider)(id, hash),
  );
  LocalDiscovery? _discovery;
  SocketHub? _hub;
  bool _started = false;
  bool _closing = false;
  Future<void>? _starting, _closed;

  DeviceIdentity get _identity => _ref.read(devicesProvider).identity;

  Map<String, NearbyDevice> get nearby => _discovery?.nearby ?? const {};

  Future<void> start() {
    if (_closing) return Future.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    _started = true;
    // Capture provider-backed identity before the first await. A container
    // disposal may begin while the operating system is still binding ports.
    final serving = server;
    final forwarding = proxy;
    final hub = _ref.read(socketHubProvider);
    _hub = hub;
    try {
      await serving.start([
        for (final d in _ref.read(devicesProvider).paired) d.certificatePem,
      ]);
      if (_closing || !_ref.mounted) return;
      await forwarding.start();
    } on SocketException catch (error, stack) {
      _log.warning('Device sync unavailable', error, stack);
      return;
    }
    if (_closing || !_ref.mounted) return;
    // Ready before a link opens, which asks for them at once.
    _ref.read(sessionHostProvider);
    _ref.read(thisDeviceProvider);
    _ref.read(linkLayerProvider);
    // Kept from the start, so one that leaves early keeps its icon.
    _ref.listen(heardDevicesProvider, (_, _) {});
    // Before discovery, which can take a while: the last address may do.
    hub.start(port: server.port);
    final discovery = _discovery = LocalDiscovery(
      identity: _identity,
      port: server.port,
      onChanged: _onNearby,
    );
    _ref.listen(devicesProvider.select((s) => s.identity), (_, renamed) {
      if (!_closing) unawaited(discovery.rename(renamed));
    });
    await discovery.start();
    if (!_closing && _ref.mounted) _ref.read(peersProvider.notifier).start();
  }

  void _onNearby(Map<String, NearbyDevice> found) {
    if (_closing || !_ref.mounted) return;
    final before = _ref.read(nearbyDevicesProvider);
    _ref.read(nearbyDevicesProvider.notifier).set(found);
    final paired = _ref.read(devicesProvider);
    for (final id in before.keys) {
      if (!found.containsKey(id)) _ref.read(peersProvider.notifier).lost(id);
    }
    for (final id in found.keys) {
      if (before[id]?.address != found[id]?.address &&
          paired.byId(id) != null) {
        _ref.read(peersProvider.notifier).found(id);
      }
    }
  }

  Future<void> setPairing(bool open) =>
      _discovery?.setPairing(open) ?? Future.value();

  /// Trusts [device] from now on and syncs with it, unless [valid] fails
  /// before it is saved. Whether it was paired.
  Future<bool> addPaired(PairedDevice device, {bool Function()? valid}) async {
    // Loaded first, so a certificate TLS refuses is never saved.
    server.trust(device.certificatePem);
    final devices = _ref.read(devicesProvider.notifier);
    if (!await devices.add(device, valid: valid)) return false;
    unawaited(_ref.read(peersProvider.notifier).syncWith(device.id));
    return true;
  }

  /// Stops syncing with [id], and tells it to do the same.
  Future<void> unpair(String id) async {
    final route = _ref.read(peersProvider.notifier).route(id);
    final removal = _drop(id);
    if (route != null) unawaited(endPairing(route));
    await removal;
  }

  /// Tells the device at [route] it is no longer paired. Best effort: one
  /// that is away learns when it is next refused.
  Future<void> endPairing(PeerRoute route) async {
    try {
      await client.call(
        route.address,
        route.fingerprint,
        '/v1/unpair',
        body: const {},
        timeout: const Duration(seconds: 5),
      );
    } catch (error) {
      _log.info('Could not tell ${route.address.host} it was unpaired: $error');
    }
  }

  @override
  Future<void> unpairedBy(PairedDevice device) {
    _log.info('${device.name} (${device.id}) unpaired this device');
    return _drop(device.id);
  }

  /// Refuses [id]'s certificate from now on, including while the change is
  /// saved.
  Future<void> _drop(String id) async {
    final device = _ref.read(devicesProvider).byId(id);
    if (device == null) return;
    final removal = _ref.read(devicesProvider.notifier).remove(id);
    client.forget(device.fingerprint);
    _ref.read(peersProvider.notifier).forget(id);
    await removal;
  }

  @override
  Future<void> link(HttpRequest request, PairedDevice device) =>
      _ref.read(socketHubProvider).accept(request, device);

  @override
  bool acceptsPairing(String step) =>
      _ref.read(pairingProvider.notifier).accepts(step);

  @override
  Future<Map<String, dynamic>> pairStep(
    String step,
    Map<String, dynamic> body,
    DeviceAddress from,
  ) => _ref.read(pairingProvider.notifier).hostStep(step, body, from);

  @override
  Future<Map<String, dynamic>> pairStart(Map<String, dynamic> body) =>
      _ref.read(pairingProvider.notifier).hostStart(body);

  @override
  Future<Map<String, dynamic>> pairReveal(Map<String, dynamic> body) =>
      _ref.read(pairingProvider.notifier).hostReveal(body);

  @override
  Future<Map<String, dynamic>> pairConfirm(
    Map<String, dynamic> body,
    DeviceAddress from,
  ) => _ref.read(pairingProvider.notifier).hostConfirm(body, from);

  @override
  PairedDevice? paired(String fingerprint) =>
      _ref.read(devicesProvider).byFingerprint(fingerprint);

  @override
  void seen(PairedDevice device, DeviceAddress address) =>
      _ref.read(peersProvider.notifier).seen(device, address);

  @override
  Future<Map<String, dynamic>> sync(
    PairedDevice device,
    Map<String, dynamic> body,
  ) => _ref.read(peersProvider.notifier).answer(device, body);

  @override
  Future<Map<String, dynamic>> library(PairedDevice device) async =>
      (await sharedLibrary(_ref)).toJson();

  @override
  SharedFile? media(PairedDevice device, String itemId) =>
      sharedFile(_ref, itemId);

  @override
  Future<Map<String, dynamic>?> subtitles(
    PairedDevice device,
    String itemId,
  ) async {
    final shared = sharedFile(_ref, itemId);
    return shared == null ? null : encodeSubtitles(shared.file.path);
  }

  @override
  Future<void> buffered(
    HttpRequest request,
    PairedDevice device,
    String itemId,
  ) => _buffered.serve(
    request,
    itemId,
    authorized: () =>
        _ref.mounted && paired(device.fingerprint)?.id == device.id,
  );

  @override
  Future<Map<String, dynamic>> continuity(PairedDevice device) async {
    final presence = await _ref.read(continuityHostProvider).presence();
    if (!_ref.mounted || paired(device.fingerprint)?.id != device.id) {
      throw const SyncRefusal('Device is no longer paired', status: 403);
    }
    return presence;
  }

  @override
  Future<Map<String, dynamic>> takePlayback(
    PairedDevice device,
    Map<String, dynamic> body,
  ) => _ref
      .read(continuityHostProvider)
      .take(
        device.id,
        device.name,
        body,
        authorized: () =>
            _ref.mounted && paired(device.fingerprint)?.id == device.id,
      );

  @override
  Future<Map<String, dynamic>> continuityCaption(
    PairedDevice device,
    Map<String, dynamic> body,
  ) async {
    final session = body['session'];
    if (session is! String) throw const FormatException('Invalid session');
    final data = await _ref.read(continuityHostProvider).caption?.call(session);
    if (!_ref.mounted || paired(device.fingerprint)?.id != device.id) {
      throw const SyncRefusal('Device is no longer paired', status: 403);
    }
    if (data == null) {
      throw const SyncRefusal('Selected captions are unavailable', status: 404);
    }
    return {'data': data};
  }

  Future<void> close() {
    _closing = true;
    return _closed ??= _close();
  }

  Future<void> _close() async {
    if (!_started) return;
    // A bind/discovery operation may complete after close was requested.
    // Drain it before closing its resources, including on provider disposal.
    await cleanupAll([
      () async => _starting,
      () async => _discovery?.stop(),
      () async => _hub?.close(),
      server.close,
      proxy.close,
      _buffered.close,
      client.close,
    ]);
  }
}
