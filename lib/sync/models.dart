import 'device_kind.dart';
import 'identity.dart';

/// Where a device listens; v6 hosts are kept bare, as [Uri] wants them.
typedef DeviceAddress = ({String host, int port});

/// Ids and names a device would send; anything longer is not one.
bool validDeviceId(String id) => id.trim().isNotEmpty && id.length <= 128;
bool validDeviceName(String name) =>
    name.trim().isNotEmpty && name.length <= 200;

/// A device the viewer paired with. Its connections must present
/// [certificatePem]; nothing else about it is trusted.
class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.name,
    required this.certificatePem,
    required this.pairedAt,
    this.address,
    this.syncedAt,
    this.kind,
    this.stamp = 0,
  });

  final String id, name, certificatePem;
  final DateTime pairedAt;

  /// Where it was last reached, tried when discovery cannot find it.
  final DeviceAddress? address;

  /// When the two last matched.
  final DateTime? syncedAt;

  /// As it last said, kept so its icon stays while it is away. Null until it
  /// has.
  final DeviceKind? kind;

  /// When it was last added to the household, by any member.
  final int stamp;

  String get fingerprint => fingerprintOfPem(certificatePem);

  PairedDevice copyWith({
    String? name,
    DeviceAddress? address,
    DateTime? syncedAt,
    DeviceKind? kind,
    int? stamp,
  }) => PairedDevice(
    id: id,
    name: name ?? this.name,
    certificatePem: certificatePem,
    pairedAt: pairedAt,
    address: address ?? this.address,
    syncedAt: syncedAt ?? this.syncedAt,
    kind: kind ?? this.kind,
    stamp: stamp ?? this.stamp,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'certificate': certificatePem,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    if (address case final a?) 'address': {'host': a.host, 'port': a.port},
    if (syncedAt case final s?) 'syncedAt': s.toUtc().toIso8601String(),
    if (kind case final k?) 'kind': k.name,
    'stamp': stamp,
  };

  /// Null when [json] is not a device, so one bad record is skipped.
  static PairedDevice? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'certificate': final String certificate,
      'pairedAt': final String pairedAt,
    }) {
      final at = DateTime.tryParse(pairedAt);
      if (at == null) return null;
      final address = switch (json['address']) {
        {'host': final String host, 'port': final int port} => (
          host: host,
          port: port,
        ),
        _ => null,
      };
      return PairedDevice(
        id: id,
        name: name,
        certificatePem: certificate,
        pairedAt: at.toLocal(),
        address: address,
        syncedAt: DateTime.tryParse(json['syncedAt'] as String? ?? '')
            ?.toLocal(),
        kind: DeviceKind.parse(json['kind']),
        stamp: json['stamp'] as int? ?? 0,
      );
    }
    return null;
  }
}

/// A Sentorr found on the local network, paired or not.
class NearbyDevice {
  const NearbyDevice({
    required this.id,
    required this.name,
    required this.address,
    required this.pairing,
    this.kind,
  });

  final String id, name;
  final DeviceAddress address;

  /// Open for pairing right now.
  final bool pairing;

  /// Null when it does not say.
  final DeviceKind? kind;
}
