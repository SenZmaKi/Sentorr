import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/android_tv.dart';
import '../devices.dart';
import '../link/link.dart';
import '../live/publisher.dart';
import 'device_info.dart';

/// From this many logical pixels on its shorter side, it is a tablet.
const _tabletSide = 600.0;

/// Asked each time: a TV may be recognised late, and a phone can unfold.
final deviceKindProvider = Provider<DeviceKind Function()>(
  (ref) => () {
    final display = PlatformDispatcher.instance.views.firstOrNull?.display;
    return deviceKind(
      defaultTargetPlatform,
      tv: isAndroidTv,
      shortestSide: display == null
          ? 0
          : display.size.shortestSide / display.devicePixelRatio,
    );
  },
);

DeviceKind deviceKind(
  TargetPlatform platform, {
  required bool tv,
  required double shortestSide,
}) {
  if (tv) return DeviceKind.tv;
  return switch (platform) {
    TargetPlatform.android || TargetPlatform.iOS =>
      shortestSide >= _tabletSide ? DeviceKind.tablet : DeviceKind.phone,
    _ => DeviceKind.computer,
  };
}

/// Tells linked devices this one's name and kind. Read before
/// `linkLayerProvider`, so a new link starts with them.
final thisDeviceProvider = Provider<void>((ref) {
  final kind = ref.read(deviceKindProvider);
  final publication = ref.read(livePublisherProvider).publish(deviceInfoTopic);
  void publish() => publication.update(
    DeviceInfo(name: ref.read(devicesProvider).identity.name, kind: kind()),
  );
  ref.listen(devicesProvider.select((d) => d.identity.name), (_, _) {
    publish();
  });
  final links = ref.read(linkHubProvider).opened.listen((_) => publish());
  ref.onDispose(() {
    links.cancel();
    publication.close();
  });
  publish();
});
