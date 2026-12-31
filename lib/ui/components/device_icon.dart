import 'package:flutter/material.dart';

import '../../sync/session/device_info.dart';

/// The mark of something on another device. The same icon and the device's
/// name everywhere, on the control or row used for local things.
IconData deviceIcon(DeviceKind? kind) => switch (kind) {
  DeviceKind.phone => Icons.smartphone_rounded,
  DeviceKind.tablet => Icons.tablet_rounded,
  DeviceKind.tv => Icons.tv_rounded,
  DeviceKind.computer => Icons.laptop_rounded,
  // Paired, but out of reach since the app opened.
  null => Icons.devices_rounded,
};
