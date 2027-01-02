import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'devices.dart';
import 'link/link.dart';
import 'open_links.dart';
import 'session/device_info.dart';
import 'session/session_topic.dart';
import 'session/shared_session.dart';
import 'session/this_device.dart';

/// Somewhere playback can be: this device or a paired one.
class PlaybackPlace {
  const PlaybackPlace({
    required this.id,
    required this.name,
    required this.kind,
    this.isHere = false,
    this.inReach = false,
    this.canPlay = false,
    this.session,
  });

  final String id, name;

  /// Null for a device not heard from since the app opened.
  final DeviceKind? kind;

  /// This device.
  final bool isHere;

  /// Linked right now, so it would answer.
  final bool inReach;

  /// Shows video. Only known while [inReach].
  final bool canPlay;

  /// What it plays. Always null for this device, whose own player knows.
  final SharedSession? session;

  bool get choosable => inReach && canPlay;
}

/// This device, then the paired ones in pairing order whether in reach or
/// not, so nothing moves as they come and go.
final playbackPlacesProvider = Provider.autoDispose<List<PlaybackPlace>>((ref) {
  final devices = ref.watch(devicesProvider);
  final links = ref.watch(openLinksProvider);
  final heard = ref.watch(heardDevicesProvider);
  return [
    PlaybackPlace(
      id: devices.identity.id,
      name: devices.identity.name,
      kind: ref.watch(deviceKindProvider)(),
      isHere: true,
      inReach: true,
      canPlay: true,
    ),
    for (final device in devices.paired)
      PlaybackPlace(
        id: device.id,
        name: heard[device.id]?.name ?? device.name,
        kind: heard[device.id]?.kind ?? device.kind,
        inReach: links.containsKey(device.id),
        canPlay:
            links[device.id]?.capabilities.contains(LinkCapability.play) ??
            false,
        session: ref.watch(sessionTopic.from(device.id)),
      ),
  ];
});

/// What each paired device last said about itself, kept once it leaves so
/// its icon and name stay. Only what arrives while this is watched, so
/// startup reads it.
final heardDevicesProvider =
    NotifierProvider<HeardDevices, Map<String, DeviceInfo>>(HeardDevices.new);

class HeardDevices extends Notifier<Map<String, DeviceInfo>> {
  final _heard = <String, DeviceInfo>{};

  @override
  Map<String, DeviceInfo> build() {
    for (final device in ref.watch(devicesProvider).paired) {
      final info = ref.watch(deviceInfoTopic.from(device.id));
      if (info != null) _heard[device.id] = info;
    }
    return {..._heard};
  }
}
