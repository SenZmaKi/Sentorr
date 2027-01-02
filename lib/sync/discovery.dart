import 'dart:async';
import 'dart:io';

import '../shared/cleanup.dart';

import 'package:bonsoir/bonsoir.dart';
import 'package:logging/logging.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'device_kind.dart';
import 'identity.dart';
import 'models.dart';
import '../shared/application_identity.dart';

final _log = Logger('sentorr.sync.discovery');

const _type = '_sentorr._tcp';

/// Announces this device over mDNS and lists the other Sentorrs on the
/// network. Failures are logged, never thrown: devices can still be
/// reached by address.
class LocalDiscovery {
  LocalDiscovery({
    required this.identity,
    required this.port,
    required this.kind,
    this.onChanged,
  });
  DeviceIdentity identity;
  final int port;

  /// Asked at each announcement.
  final DeviceKind Function() kind;

  /// The devices found changed.
  final void Function(Map<String, NearbyDevice> nearby)? onChanged;

  final _nearby = <String, NearbyDevice>{};

  /// Service names to device ids, since a lost service carries only its name.
  final _names = <String, String>{};

  /// The service name each nearby device was last resolved under, so losing
  /// an older name (e.g. after a rename) keeps the newer resolution.
  final _current = <String, String>{};
  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _events;
  bool _pairing = false;
  bool _stopped = false;

  Map<String, NearbyDevice> get nearby => Map.unmodifiable(_nearby);

  Future<void> start() async {
    await _announce();
    if (_stopped) return;
    try {
      final discovery = _discovery = BonsoirDiscovery(type: _type);
      await discovery.initialize();
      if (_stopped) return;
      _events = discovery.eventStream?.listen(
        (e) => onEvent(e, discovery),
        onError: (Object error) => _log.warning('Discovery failed', error),
      );
      await discovery.start();
    } catch (error, stack) {
      _log.warning('Discovery unavailable', error, stack);
    }
  }

  /// Announces whether this device is open for pairing.
  Future<void> setPairing(bool open) async {
    if (open == _pairing) return;
    _pairing = open;
    await _announce();
  }

  /// Announces under [renamed]'s name from now on.
  Future<void> rename(DeviceIdentity renamed) async {
    identity = renamed;
    await _announce();
  }

  /// Announcements in order, so a quick close and reopen cannot overlap.
  Future<void> _announcing = Future.value();

  Future<void> _announce() => _stopped
      ? Future.value()
      : _announcing = _announcing.then((_) => _replaceBroadcast());

  Future<void> _replaceBroadcast() async {
    if (_stopped) return;
    try {
      await _broadcast?.stop();
      final broadcast = _broadcast = BonsoirBroadcast(
        service: BonsoirService(
          name: identity.name,
          type: _type,
          port: port,
          attributes: {
            'id': identity.id,
            'v': '1',
            'kind': kind().name,
            'channel': ApplicationIdentity.channel,
            if (_pairing) 'pair': '1',
          },
        ),
      );
      await broadcast.initialize();
      await broadcast.start();
    } catch (error, stack) {
      _log.warning('Could not announce this device', error, stack);
    }
  }

  @visibleForTesting
  void onEvent(BonsoirDiscoveryEvent event, [BonsoirDiscovery? discovery]) {
    if (_stopped) return;
    switch (event) {
      // Android sends updates whole, and asking again makes it send another.
      case BonsoirDiscoveryServiceUpdatedEvent(:final service)
          when Platform.isAndroid &&
              service.attributes['id'] != null &&
              service.hostAddresses.isNotEmpty:
        _resolved(service);
      case BonsoirDiscoveryServiceFoundEvent(:final service):
      case BonsoirDiscoveryServiceUpdatedEvent(:final service):
        if (discovery != null && service.attributes['id'] != identity.id) {
          service.resolve(discovery.serviceResolver);
        }
      case BonsoirDiscoveryServiceResolvedEvent(:final service):
        _resolved(service);
      case BonsoirDiscoveryServiceLostEvent(:final service):
        final id = _names.remove(service.name);
        if (id == null || _current[id] != service.name) return;
        _current.remove(id);
        if (_nearby.remove(id) != null) onChanged?.call(nearby);
      default:
    }
  }

  void _resolved(BonsoirService service) {
    final id = service.attributes['id'];
    final host = _pickHost(service.hostAddresses);
    if (id == null || id == identity.id || host == null) return;
    _names[service.name] = id;
    _current[id] = service.name;
    _nearby[id] = NearbyDevice(
      id: id,
      name:
          service.attributes['channel'] == 'nightly' &&
              !service.name.contains('Nightly')
          ? '${service.name} (Nightly)'
          : service.name,
      address: (host: host, port: service.port),
      pairing: service.attributes['pair'] == '1',
      kind: DeviceKind.parse(service.attributes['kind']),
    );
    _log.fine('Found ${service.name} at $host:${service.port}');
    onChanged?.call(nearby);
  }

  /// An IPv4 address when there is one; a link-local v6 one needs a zone
  /// that URIs cannot carry portably.
  static String? _pickHost(List<String> addresses) {
    final parsed = addresses.map(InternetAddress.tryParse).nonNulls;
    return (parsed
                .where((a) => a.type == InternetAddressType.IPv4)
                .firstOrNull ??
            parsed.where((a) => !a.isLinkLocal).firstOrNull)
        ?.address;
  }

  Future<void> stop() async {
    _stopped = true;
    await cleanupAll([
      () => _announcing,
      () async => _events?.cancel(),
      () async => _discovery?.stop(),
      () async => _broadcast?.stop(),
    ]);
  }
}
