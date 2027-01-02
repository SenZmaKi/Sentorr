part of 'pairing.dart';

/// The joiner, as the host knows it mid-pairing.
class _Joiner {
  _Joiner(this.id, this.name, this.certificatePem, this.commitment, this.host);
  final String id, name, certificatePem, commitment;

  /// Where it called from; later steps from elsewhere are not its own.
  final String host;
  final nonce = pairingNonce();
  final decision = Completer<bool>();
  String? code;
  bool confirming = false;
}

/// The host's side of pairing, called by the server.
mixin _PairingHost on Notifier<PairingState> {
  _Joiner? _joiner;

  /// Whether the viewer could answer a device that asks to pair without
  /// pairing being open here. Set by what would show the question.
  bool Function()? canAsk;

  /// The pairing under way was asked for by the other device.
  bool _asked = false;

  /// Asked for and turned down or abandoned in a row.
  int _unwanted = 0;

  /// Anyone on the network can ask, so not for ever.
  static const _patience = 3;

  bool get _askable =>
      state is PairingIdle &&
      _unwanted < _patience &&
      (canAsk?.call() ?? false);
  abstract Timer? _stepTimer;
  int get _session;
  DeviceIdentity get _me;
  void _fail(String message);
  void _release(String why);
  Future<bool> _paired(PairedDevice device, int session);

  /// Whether the server should read a [step] body at all.
  bool accepts(String step) => switch (step) {
    'start' => _joiner == null && (state is PairingOpen || _askable),
    'reveal' => _joiner != null,
    // Answered even when over, so the joiner learns it was not accepted.
    'confirm' => true,
    _ => false,
  };

  /// [step] of pairing, from a joiner at [from].
  Future<Map<String, dynamic>> hostStep(
    String step,
    Map<String, dynamic> body,
    DeviceAddress from,
  ) => switch (step) {
    'start' => hostStart(body, from: from),
    'reveal' => hostReveal(body, from: from),
    'confirm' => hostConfirm(body, from),
    _ => throw const SyncRefusal('Unknown', status: 404),
  };

  /// A step from somewhere other than the joiner that started.
  void _checkSource(_Joiner joiner, DeviceAddress? from) {
    if (from != null && from.host != joiner.host) {
      _log.info(
        'Ignoring a pairing step from ${from.host}; '
        '${joiner.name} is pairing from ${joiner.host}',
      );
      throw const SyncRefusal('Not pairing');
    }
  }

  Future<Map<String, dynamic>> hostStart(
    Map<String, dynamic> body, {
    DeviceAddress? from,
  }) async {
    final asked = state is! PairingOpen;
    if (_joiner != null || asked && !_askable) {
      throw const SyncRefusal('Not open for pairing');
    }
    final id = body['id'], name = body['name'];
    final pem = body['certificate'], commitment = body['commitment'];
    if (id is! String ||
        name is! String ||
        pem is! String ||
        commitment is! String ||
        !validDeviceId(id) ||
        !validDeviceName(name) ||
        commitment.length > 128 ||
        id == _me.id) {
      throw const SyncRefusal('Bad request', status: 400);
    }
    if (!isCertificatePem(pem)) {
      _log.info('Refused pairing from $name ($id): unreadable certificate');
      throw const SyncRefusal('Bad certificate', status: 400);
    }
    _asked = asked;
    _log.info('$name ($id) ${asked ? 'asks to pair' : 'is pairing'}');
    final joiner = _joiner = _Joiner(
      id,
      name,
      pem,
      commitment,
      from?.host ?? '',
    );
    state = PairingConnecting(name);
    // One joiner at a time; and one that goes quiet must not hold the slot.
    // The announcement is left alone: restarting it mid-handshake makes
    // other devices lose and re-find this one.
    _stepTimer?.cancel();
    _stepTimer = Timer(PairingNotifier.step, () {
      if (_joiner == joiner && joiner.code == null) {
        _release("$name didn't finish");
      }
    });
    final me = _me;
    return {
      'id': me.id,
      'name': me.name,
      'certificate': me.certificatePem,
      'nonce': joiner.nonce,
    };
  }

  Future<Map<String, dynamic>> hostReveal(
    Map<String, dynamic> body, {
    DeviceAddress? from,
  }) async {
    final joiner = _joiner;
    final nonce = body['nonce'];
    if (joiner == null || joiner.code != null) {
      throw const SyncRefusal('Not pairing');
    }
    _checkSource(joiner, from);
    if (nonce is! String || pairingCommitment(nonce) != joiner.commitment) {
      _release("${joiner.name}'s pairing didn't add up");
      throw const SyncRefusal('Commitment mismatch');
    }
    final String code;
    try {
      code = pairingCode(
        joinerFingerprint: fingerprintOfPem(joiner.certificatePem),
        hostFingerprint: _me.fingerprint,
        joinerNonce: nonce,
        hostNonce: joiner.nonce,
      );
    } catch (_) {
      _release("${joiner.name}'s certificate was unreadable");
      throw const SyncRefusal('Bad certificate', status: 400);
    }
    joiner.code = code;
    _stepTimer?.cancel();
    _stepTimer = Timer(
      PairingNotifier.window,
      () => _fail('Pairing timed out'),
    );
    state = PairingCompare(code, joiner.name);
    return const {};
  }

  Future<Map<String, dynamic>> hostConfirm(
    Map<String, dynamic> body,
    DeviceAddress from,
  ) async {
    final joiner = _joiner;
    // Cancelled or timed out here first.
    if (joiner == null || joiner.code == null) return {'accepted': false};
    _checkSource(joiner, from);
    // Closed there while waiting for the viewer here.
    if (joiner.confirming && body['accepted'] == false) {
      _fail('${joiner.name} cancelled pairing');
      return {'accepted': false};
    }
    // One answer per attempt; a repeat cannot pair it twice.
    if (joiner.confirming) throw const SyncRefusal('Already confirming');
    joiner.confirming = true;
    if (body['accepted'] != true) {
      _fail("The codes didn't match on ${joiner.name}");
      return {'accepted': false};
    }
    final session = _session;
    final accepted = await joiner.decision.future;
    if (!accepted || _joiner != joiner || session != _session) {
      return {'accepted': false};
    }
    try {
      if (!await _paired(
        PairedDevice(
          id: joiner.id,
          name: joiner.name,
          kind: ref.read(nearbyDevicesProvider)[joiner.id]?.kind,
          certificatePem: joiner.certificatePem,
          pairedAt: DateTime.now(),
          address: from,
        ),
        session,
      )) {
        return {'accepted': false};
      }
    } catch (error) {
      return {'accepted': false};
    }
    return {'accepted': true};
  }
}
