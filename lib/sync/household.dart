import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'device_kind.dart';
import 'devices.dart';
import 'live/topic.dart';
import 'models.dart';

/// What a device knows of its household beyond who is in it. Whoever was
/// added or removed last, by [stampAfter], is taken by every member.
class Household {
  const Household({this.joined = 0, this.removed = const {}});

  /// When this device itself was last added.
  final int joined;

  /// Devices removed, and when. Without these a member that was away would
  /// bring them back.
  final Map<String, int> removed;

  Map<String, dynamic> toJson() => {'joined': joined, 'removed': removed};

  static Household fromJson(Object? json) => switch (json) {
    {
      'joined': final int joined,
      'removed': final Map<String, dynamic> removed,
    } =>
      Household(
        joined: joined,
        removed: {
          for (final MapEntry(:key, :value) in removed.entries)
            if (value is int) key: value,
        },
      ),
    _ => const Household(),
  };
}

/// Now, or just past [earlier] where clocks disagree.
int stampAfter(int earlier) =>
    max(DateTime.now().millisecondsSinceEpoch, earlier + 1);

/// A device's view of the household, itself included.
class HouseholdRoster {
  const HouseholdRoster({required this.devices, required this.removed});

  factory HouseholdRoster.of(DevicesState state) => HouseholdRoster(
    devices: [
      PairedDevice(
        id: state.identity.id,
        name: state.identity.name,
        certificatePem: state.identity.certificatePem,
        pairedAt: DateTime.fromMillisecondsSinceEpoch(0),
        stamp: state.household.joined,
      ),
      ...state.paired,
    ],
    removed: state.household.removed,
  );

  final List<PairedDevice> devices;
  final Map<String, int> removed;
}

/// Who each device trusts. Any member may add or remove any other, so what
/// one says needs no signature beyond the link's own certificate.
final householdTopic = LiveTopic<HouseholdRoster>(
  'household',
  encode: (roster) => {
    'devices': [
      for (final d in roster.devices)
        {
          'id': d.id,
          'name': d.name,
          'kind': ?d.kind?.name,
          'certificate': d.certificatePem,
          'stamp': d.stamp,
          if (d.address case final a?)
            'address': {'host': a.host, 'port': a.port},
        },
    ],
    'removed': roster.removed,
  },
  decode: (json) => switch (json) {
    {
      'devices': final List<dynamic> devices,
      'removed': final Map<String, dynamic> removed,
    } =>
      HouseholdRoster(
        devices: [for (final d in devices) ?_device(d)],
        removed: {
          for (final MapEntry(:key, :value) in removed.entries)
            if (value is int) key: value,
        },
      ),
    _ => null,
  },
);

PairedDevice? _device(Object? json) => switch (json) {
  {
    'id': final String id,
    'name': final String name,
    'certificate': final String certificate,
    'stamp': final int stamp,
  }
      when validDeviceId(id) && validDeviceName(name) =>
    PairedDevice(
      id: id,
      name: name,
      certificatePem: certificate,
      pairedAt: DateTime.now(),
      stamp: stamp,
      kind: DeviceKind.parse(json['kind']),
      address: switch (json['address']) {
        {'host': final String host, 'port': final int port} => (
          host: host,
          port: port,
        ),
        _ => null,
      },
    ),
  _ => null,
};

/// What each paired device last said of the household, while linked.
final heardRostersProvider = Provider<Map<String, HouseholdRoster>>(
  (ref) => {
    for (final device in ref.watch(devicesProvider).paired)
      device.id: ?ref.watch(householdTopic.from(device.id)),
  },
);

/// What taking another device's roster changed here.
class HouseholdChange {
  const HouseholdChange({
    this.added = const [],
    this.dropped = const [],
    this.left = false,
  });

  final List<PairedDevice> added, dropped;

  /// This device itself was removed, so it dropped everyone.
  final bool left;
}
