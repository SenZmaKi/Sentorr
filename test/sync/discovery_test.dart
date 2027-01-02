import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/device_kind.dart';
import 'package:sentorr/sync/discovery.dart';
import 'package:sentorr/sync/identity.dart';

BonsoirService _service(String name) => BonsoirService(
  name: name,
  type: '_sentorr._tcp',
  port: 47615,
  attributes: const {'id': 'peer', 'channel': 'stable', 'kind': 'tv'},
  hostAddresses: const ['10.0.0.2'],
);

void main() {
  test('losing a renamed device\'s old name keeps the new one', () {
    final discovery = LocalDiscovery(
      identity: DeviceIdentity.generate('Me'),
      port: 1,
      kind: () => DeviceKind.computer,
    );
    discovery
      ..onEvent(BonsoirDiscoveryServiceResolvedEvent(service: _service('Old')))
      ..onEvent(BonsoirDiscoveryServiceResolvedEvent(service: _service('New')))
      ..onEvent(BonsoirDiscoveryServiceLostEvent(service: _service('Old')));
    expect(discovery.nearby['peer']?.name, 'New');
    expect(discovery.nearby['peer']?.kind, DeviceKind.tv);
    discovery.onEvent(
      BonsoirDiscoveryServiceLostEvent(service: _service('New')),
    );
    expect(discovery.nearby, isEmpty);
  });
}
