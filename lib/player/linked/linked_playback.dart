import 'package:flutter/foundation.dart';

import '../../sync/session/device_info.dart';
import '../../sync/session/shared_session.dart';

/// The device playback is on, as the viewer knows it.
@immutable
class LinkedDevice {
  const LinkedDevice({required this.name, this.kind, this.inReach = true});

  final String name;

  /// Null until it has said.
  final DeviceKind? kind;
  final bool inReach;

  LinkedDevice get outOfReach =>
      LinkedDevice(name: name, kind: kind, inReach: false);

  @override
  bool operator ==(Object other) =>
      other is LinkedDevice &&
      other.name == name &&
      other.kind == kind &&
      other.inReach == inReach;

  @override
  int get hashCode => Object.hash(name, kind, inReach);
}

/// Playback on another device that this one shows and controls.
class LinkedPlayback {
  const LinkedPlayback({
    required this.deviceId,
    required this.device,
    required this.session,
    this.asked = false,
    this.handedOver = false,
  });

  final String deviceId;
  final LinkedDevice device;

  /// The last known while the device is out of reach.
  final SharedSession session;

  /// The viewer opened it, rather than it showing up by itself.
  final bool asked;

  /// It has just left this device, whose player shows it on as it was.
  final bool handedOver;
}
