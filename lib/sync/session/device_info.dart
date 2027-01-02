import '../device_kind.dart';
import '../live/topic.dart';

export '../device_kind.dart';

/// What each device says about itself while linked.
final deviceInfoTopic = LiveTopic<DeviceInfo>(
  'device',
  encode: (info) => {'name': info.name, 'kind': info.kind.name},
  decode: (json) => switch (json) {
    {'name': final String name} => DeviceInfo(
      name: name,
      // A kind this build does not know still has a name.
      kind: DeviceKind.parse(json['kind']) ?? DeviceKind.computer,
    ),
    _ => null,
  },
);

class DeviceInfo {
  const DeviceInfo({required this.name, required this.kind});
  final String name;
  final DeviceKind kind;
}
