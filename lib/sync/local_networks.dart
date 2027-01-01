import 'dart:io';

final _elsewhere = RegExp(
  r'^(rmnet|ccmni|pdp|v4-|tun|utun|tap|wg|ppp|ipsec|vgate|docker|veth|br-)',
  caseSensitive: false,
);

/// Those of [interfaces] another device at home can reach: not mobile data,
/// VPNs or containers. All of them when none is left, as names are a guess.
List<NetworkInterface> localNetworks(List<NetworkInterface> interfaces) {
  final local = [
    for (final i in interfaces)
      if (!_elsewhere.hasMatch(i.name)) i,
  ];
  return local.isEmpty ? interfaces : local;
}
