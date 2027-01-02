import 'models.dart';

sealed class PairingState {
  const PairingState();
}

class PairingIdle extends PairingState {
  const PairingIdle();
}

/// This device waits for another to pair with it.
class PairingOpen extends PairingState {
  const PairingOpen(this.closesAt);
  final DateTime closesAt;
}

/// This device is contacting [name].
class PairingConnecting extends PairingState {
  const PairingConnecting(this.name);
  final String name;
}

/// Both devices show [code]; the viewer checks they match.
class PairingCompare extends PairingState {
  const PairingCompare(this.code, this.peerName, {this.waiting = false});
  final String code, peerName;

  /// This device's viewer chose; the other's has not yet.
  final bool waiting;
}

class PairingDone extends PairingState {
  const PairingDone(this.peerName, {this.device});
  final String peerName;
  final PairedDevice? device;
}

class PairingFailed extends PairingState {
  const PairingFailed(this.message);
  final String message;
}
