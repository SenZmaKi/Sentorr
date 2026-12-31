import 'dart:async';
import 'dart:io';

import 'file_version.dart';
import 'models.dart';

/// A request the server refuses with [message] for the viewer, e.g. a
/// pairing attempt while pairing is closed.
class SyncRefusal implements Exception {
  const SyncRefusal(this.message, {this.status = HttpStatus.conflict});
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// What the server answers with. Pairing comes from devices not yet
/// trusted; everything else only from a paired device's certificate.
abstract interface class SyncRoutes {
  Future<Map<String, dynamic>> pairStart(Map<String, dynamic> body);
  Future<Map<String, dynamic>> pairReveal(Map<String, dynamic> body);
  Future<Map<String, dynamic>> pairConfirm(
    Map<String, dynamic> body,
    DeviceAddress from,
  );

  /// The paired device with this certificate fingerprint, if any.
  PairedDevice? paired(String fingerprint);

  /// [device] reached this one from [address].
  void seen(PairedDevice device, DeviceAddress address);
  Future<Map<String, dynamic>> sync(
    PairedDevice device,
    Map<String, dynamic> body,
  );

  /// What this device shares: finished files and downloads under way.
  FutureOr<Map<String, dynamic>> library(PairedDevice device);
  SharedFile? media(PairedDevice device, String itemId);
}

/// Pairing steps bound to where the joiner called from, so another caller on
/// the network cannot answer for it. Routes without it get the plain steps.
abstract interface class BoundPairingRoutes {
  /// Whether [step] can be taken now; checked before reading its body.
  bool acceptsPairing(String step);
  Future<Map<String, dynamic>> pairStep(
    String step,
    Map<String, dynamic> body,
    DeviceAddress from,
  );
}

abstract interface class BufferedSyncRoutes {
  Future<void> buffered(
    HttpRequest request,
    PairedDevice device,
    String itemId,
  );
}

/// The subtitle files beside a finished download; null when not shared.
abstract interface class SubtitleRoutes {
  Future<Map<String, dynamic>?> subtitles(PairedDevice device, String itemId);
}

/// Hears that a paired device ended the pairing, so both sides forget it.
abstract interface class UnpairRoutes {
  Future<void> unpairedBy(PairedDevice device);
}

/// Takes over [request] as the live connection with a paired device.
abstract interface class LinkRoutes {
  Future<void> link(HttpRequest request, PairedDevice device);
}

abstract interface class ContinuityRoutes {
  Future<Map<String, dynamic>> continuity(PairedDevice device);
  Future<Map<String, dynamic>> takePlayback(
    PairedDevice device,
    Map<String, dynamic> body,
  );
}

abstract interface class ContinuityCaptionRoutes {
  Future<Map<String, dynamic>> continuityCaption(
    PairedDevice device,
    Map<String, dynamic> body,
  );
}
