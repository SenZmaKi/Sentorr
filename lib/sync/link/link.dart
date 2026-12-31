import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'hub.dart';
import 'messages.dart';

export 'messages.dart';

/// What a device can do for the others.
enum LinkCapability {
  /// Show video.
  play,

  /// Drive playback elsewhere.
  control,

  /// Keep files and serve them.
  store,

  /// Offer its keyboard to a device without one.
  type,
}

/// The one live connection to a paired device. A transport implements it;
/// everything above knows only this.
abstract interface class PeerLink {
  /// The paired device at the other end.
  String get deviceId;
  Set<LinkCapability> get capabilities;

  /// Known messages, in order. Closes with the link.
  Stream<LinkMessage> get messages;
  bool get isOpen;

  /// Queued in order. Dropped, not thrown, once closed.
  void send(LinkMessage message);

  /// Add to this device's [LinkHub.now] for the other's. Null until measured.
  Duration? get clockOffset;

  /// Asks whether the other device is still there, and closes the link when
  /// nothing arrives [within] that. Whether it is still open.
  Future<bool> check({Duration within});

  Future<void> get closed;
  Future<void> close();
}

/// The links to every paired device in reach.
abstract interface class LinkHub {
  /// By device id. One device never has two.
  Map<String, PeerLink> get links;

  /// Each link as it opens. A replaced one closes first.
  Stream<PeerLink> get opened;

  /// This device's monotonic clock, which [PeerLink.clockOffset] relates to
  /// the other's. Never the wall clock.
  Duration get now;
}

final linkHubProvider = Provider<LinkHub>(
  (ref) => ref.watch(socketHubProvider),
);
