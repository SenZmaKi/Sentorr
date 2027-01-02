import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'client.dart';
import 'devices.dart';
import 'identity.dart';
import 'models.dart';
import 'pairing_code.dart';
import 'peer_problem.dart';
import 'server.dart';
import 'service.dart';
import 'pairing_state.dart';

export 'pairing_state.dart';

part 'pairing_host.dart';

final _log = Logger('sentorr.sync.pairing');

/// The host, as the joiner knows it mid-pairing.
typedef _Host = ({DeviceAddress address, String id, String name, String pem});

final pairingProvider = NotifierProvider<PairingNotifier, PairingState>(
  PairingNotifier.new,
);

/// Pairs this device with another: one opens for pairing, the other joins
/// it, and both viewers confirm the same six digits.
class PairingNotifier extends Notifier<PairingState> with _PairingHost {
  /// How long pairing stays open, and how long each viewer has to choose.
  static const window = Duration(minutes: 5);

  /// How long a joiner may take between the steps before the host moves on.
  static const step = Duration(seconds: 30);

  /// What pairs is on screen, so a device that asks needs nothing more.
  bool attended = false;

  Timer? _openTimer;
  @override
  Timer? _stepTimer;
  _Host? _host;
  DateTime? _closesAt;

  /// Bumped whenever pairing restarts or ends, so a request still in flight
  /// from before cannot touch what came after.
  @override
  int _session = 0;

  @override
  PairingState build() {
    ref.onDispose(() {
      _openTimer?.cancel();
      _stepTimer?.cancel();
    });
    return const PairingIdle();
  }

  @override
  DeviceIdentity get _me => ref.read(devicesProvider).identity;

  void _announce(bool open) =>
      unawaited(ref.read(syncServiceProvider).setPairing(open));

  /// Lets one other device pair with this one for [window].
  void open() {
    _reset();
    _unwanted = 0;
    final closesAt = _closesAt = DateTime.now().add(window);
    state = PairingOpen(closesAt);
    _openTimer = Timer(window, () {
      if (state is PairingOpen) close();
    });
    _announce(true);
  }

  /// Ends pairing, cancelling one in progress.
  void close() {
    final host = _host;
    final compare = state;
    if (host != null && compare is PairingCompare) {
      // Tell the host now rather than leaving it to time out.
      unawaited(_tell(host, false));
    }
    _reset();
    _announce(false);
    state = const PairingIdle();
  }

  Future<void> _tell(_Host host, bool accepted) async {
    try {
      await ref.read(syncServiceProvider).client.pair(host.address, 'confirm', {
        'accepted': accepted,
      });
    } catch (error) {
      _log.info('Could not tell ${host.name}: $error');
    }
  }

  void _reset() {
    _session++;
    if (_asked) {
      _asked = false;
      _unwanted++;
    }
    _openTimer?.cancel();
    _stepTimer?.cancel();
    if (_joiner?.decision.isCompleted == false) {
      _joiner!.decision.complete(false);
    }
    _joiner = null;
    _host = null;
    _closesAt = null;
  }

  @override
  void _fail(String message) {
    _log.info('Pairing failed: $message');
    _reset();
    _announce(false);
    state = PairingFailed(message);
  }

  /// The host drops its joiner and waits for another, if there is time.
  @override
  void _release(String why) {
    _log.info('Dropping joiner: $why');
    final closesAt = _closesAt;
    if (closesAt == null || !closesAt.isAfter(DateTime.now())) {
      return close();
    }
    _stepTimer?.cancel();
    if (_joiner?.decision.isCompleted == false) {
      _joiner!.decision.complete(false);
    }
    _joiner = null;
    _session++;
    state = PairingOpen(closesAt);
    _announce(true);
  }

  /// Pairs with the device at [address], which must be open for pairing.
  Future<void> join(DeviceAddress address, {String? name}) async {
    _reset();
    _announce(false);
    final session = _session;
    state = PairingConnecting(name ?? address.host);
    final client = ref.read(syncServiceProvider).client;
    final me = _me;
    final nonce = pairingNonce();
    try {
      final start = await client.pair(address, 'start', {
        'id': me.id,
        'name': me.name,
        'certificate': me.certificatePem,
        'commitment': pairingCommitment(nonce),
      });
      if (session != _session) return;
      final body = start.body;
      final pem = body['certificate'], id = body['id'];
      final hostName = body['name'], hostNonce = body['nonce'];
      if (pem is! String ||
          id is! String ||
          hostName is! String ||
          hostNonce is! String ||
          !validDeviceId(id) ||
          !validDeviceName(hostName) ||
          id == me.id ||
          !isCertificatePem(pem) ||
          fingerprintOfPem(pem) != start.fingerprint) {
        return _fail("That device's answer didn't add up");
      }
      await client.pair(address, 'reveal', {'nonce': nonce});
      if (session != _session) return;
      _host = (address: address, id: id, name: hostName, pem: pem);
      state = PairingCompare(
        pairingCode(
          joinerFingerprint: me.fingerprint,
          hostFingerprint: start.fingerprint,
          joinerNonce: nonce,
          hostNonce: hostNonce,
        ),
        hostName,
      );
      _stepTimer = Timer(window, () => _fail('Pairing timed out'));
    } catch (error) {
      if (session == _session) _fail(_explain(error, name ?? address.host));
    }
  }

  /// What went wrong, as the viewer should read it.
  String _explain(Object error, String device) => switch (error) {
    TimeoutException() =>
      "$device didn't respond. Check that Sentorr is open on it and that "
          'it is on the same network.',
    SyncRefusal(message: 'Not open for pairing') ||
    PeerException(message: 'Not open for pairing') =>
      '$device can’t pair right now. Stop what plays on it, or open '
          'Settings → Sync & backup → Pair a device there, then try again.',
    _ => peerProblem(error),
  };

  /// The viewer's answer to whether both devices show the same code.
  Future<void> decide(bool match) async {
    final compare = state;
    if (compare is! PairingCompare || compare.waiting) return;
    final session = _session;
    if (_joiner case final joiner?) {
      joiner.decision.complete(match);
      if (!match) return _fail('Pairing cancelled');
      state = PairingCompare(compare.code, compare.peerName, waiting: true);
      return;
    }
    final host = _host;
    if (host == null) return;
    if (!match) {
      // Do not make the viewer wait on the network to back out.
      unawaited(_tell(host, false));
      return _fail('Pairing cancelled');
    }
    state = PairingCompare(compare.code, compare.peerName, waiting: true);
    try {
      final answer = await ref.read(syncServiceProvider).client.pair(
        host.address,
        'confirm',
        {'accepted': true},
        timeout: window + const Duration(seconds: 10),
      );
      if (session != _session) {
        // Closed here as the host paired: it must not list this device.
        if (answer.body['accepted'] == true) {
          await ref.read(syncServiceProvider).endPairing((
            address: host.address,
            fingerprint: answer.fingerprint,
          ));
        }
        return;
      }
      if (answer.body['accepted'] != true) {
        return _fail("${host.name} didn't confirm the code");
      }
      await _paired(
        PairedDevice(
          id: host.id,
          name: host.name,
          kind: ref.read(nearbyDevicesProvider)[host.id]?.kind,
          certificatePem: host.pem,
          pairedAt: DateTime.now(),
          address: host.address,
        ),
        session,
      );
    } catch (error) {
      if (session == _session) _fail(_explain(error, host.name));
    }
  }

  /// Saves [device] as paired unless pairing ended meanwhile; a failure
  /// ends pairing and rethrows. Whether it was paired.
  @override
  Future<bool> _paired(PairedDevice device, int session) async {
    final bool added;
    try {
      added = await ref
          .read(syncServiceProvider)
          .addPaired(device, valid: () => ref.mounted && session == _session);
    } catch (error) {
      _log.warning('Could not save pairing with ${device.name}: $error');
      if (session == _session) _fail("Couldn't save the pairing. Try again.");
      rethrow;
    }
    if (!added || session != _session) {
      _log.info('Pairing with ${device.name} ended before it was saved');
      return false;
    }
    _asked = false;
    _unwanted = 0;
    _reset();
    _announce(false);
    state = PairingDone(device.name, device: device);
    return true;
  }
}
