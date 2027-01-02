import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'client.dart';
import 'devices.dart';
import 'household.dart';
import 'identity.dart';
import 'live/publisher.dart';
import 'models.dart';
import 'media_proxy.dart';
import 'peers.dart';
import 'server.dart';

final _log = Logger('sentorr.sync.household');

/// Keeps every device of the household trusting the same ones: pairing with
/// one member, or removing one, reaches the rest over their links.
class HouseholdSync {
  HouseholdSync(
    this._ref, {
    required this._server,
    required this._client,
    required this._tell,
  });

  final Ref _ref;
  final SyncServer _server;
  final PeerClient _client;

  /// Tells a device that it was removed.
  final Future<void> Function(PeerRoute route) _tell;

  /// Shares this device's list and takes the others'. Before the links open.
  List<ProviderSubscription<Object?>> start() {
    final roster = _ref
        .read(livePublisherProvider)
        .publish(
          householdTopic,
          HouseholdRoster.of(_ref.read(devicesProvider)),
        );
    return [
      _ref.container.listen<DevicesState>(
        devicesProvider,
        (_, now) => roster.update(HouseholdRoster.of(now)),
      ),
      _ref.container.listen<Map<String, HouseholdRoster>>(
        heardRostersProvider,
        (was, now) {
          for (final MapEntry(key: id, value: heard) in now.entries) {
            if (!identical(was?[id], heard)) unawaited(_merge(id, heard));
          }
        },
      ),
    ];
  }

  /// Trusts no one any more, as this device was removed.
  Future<void> leave() {
    final all = _ref.read(devicesProvider).paired;
    final leaving = _ref.read(devicesProvider.notifier).leave();
    for (final device in all) {
      _client.forget(device.fingerprint);
      _ref.read(peersProvider.notifier).forget(device.id);
    }
    return leaving;
  }

  /// Takes [from]'s word on who is in the household.
  Future<void> _merge(String from, HouseholdRoster roster) async {
    if (!_ref.mounted) return;
    final known = _ref.read(devicesProvider);
    final usable = [
      for (final d in roster.devices)
        if (d.id == known.identity.id || known.byId(d.id) != null || _trusts(d))
          d,
    ];
    final peers = _ref.read(peersProvider.notifier);
    final routes = {for (final d in known.paired) d.id: peers.route(d.id)};
    try {
      final change = await _ref
          .read(devicesProvider.notifier)
          .merge(
            HouseholdRoster(devices: usable, removed: roster.removed),
            from: from,
          );
      if (!_ref.mounted) return;
      for (final device in change.dropped) {
        _client.forget(device.fingerprint);
        peers.forget(device.id);
        final route = routes[device.id];
        // It may be out of reach of whoever removed it.
        if (!change.left && route != null) {
          unawaited(_tell(route));
        }
      }
    } catch (error, stack) {
      _log.warning("Could not take $from's list of devices", error, stack);
    }
  }

  /// Whether [device]'s certificate can be used. Trusting it only lets it
  /// finish a handshake; being paired is checked on every request.
  bool _trusts(PairedDevice device) {
    if (!isCertificatePem(device.certificatePem)) {
      _log.info('Skipping ${device.name}: its certificate is unreadable');
      return false;
    }
    try {
      _server.trust(device.certificatePem);
      return true;
    } catch (error) {
      _log.info('Skipping ${device.name}: its certificate is refused: $error');
      return false;
    }
  }
}
