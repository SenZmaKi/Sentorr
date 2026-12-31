import '../live/topic.dart';

/// What a device is, for its icon.
enum DeviceKind { phone, tablet, tv, computer }

/// What each device says about itself while linked.
final deviceInfoTopic = LiveTopic<DeviceInfo>(
  'device',
  encode: (info) => {'name': info.name, 'kind': info.kind.name},
  decode: (json) => switch (json) {
    {'name': final String name} => DeviceInfo(
      name: name,
      // A kind this build does not know still has a name.
      kind:
          DeviceKind.values.where((k) => k.name == json['kind']).firstOrNull ??
          DeviceKind.computer,
    ),
    _ => null,
  },
);

class DeviceInfo {
  const DeviceInfo({required this.name, required this.kind});
  final String name;
  final DeviceKind kind;
}
