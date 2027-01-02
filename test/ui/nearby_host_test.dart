import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/device_kind.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/nearby_offer.dart';
import 'package:sentorr/sync/pairing.dart';
import 'package:sentorr/sync/service.dart';
import 'package:sentorr/ui/components/devices/nearby_host.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_sync.dart';

class _Pairing extends PairingNotifier {
  final joined = <DeviceAddress>[];

  @override
  Future<void> join(DeviceAddress address, {String? name}) async {
    joined.add(address);
    state = PairingConnecting(name!);
  }

  void show(PairingState next) => state = next;
}

class _Store extends JsonFileStore {
  _Store() : super(File('unused'));
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> read() async => saved;
  @override
  Future<void> write(Map<String, dynamic> json) async => saved = json;
}

const NearbyDevice _tv = NearbyDevice(
  id: 'tv',
  name: 'Living room TV',
  address: (host: '192.168.1.2', port: 1),
  pairing: false,
  kind: DeviceKind.tv,
);

void main() {
  final bar = find.text('Living room TV is nearby');

  Future<(ProviderContainer, _Pairing, _Store)> show(
    WidgetTester tester, {
    bool enabled = true,
  }) async {
    final store = _Store();
    final container = ProviderContainer(
      overrides: [
        ...syncOverrides(),
        pairingProvider.overrideWith(_Pairing.new),
        nearbyDismissalsStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: NearbyHost(enabled: enabled, child: const SizedBox()),
          ),
        ),
      ),
    );
    container.read(nearbyDevicesProvider.notifier).set({'tv': _tv});
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    final pairing = container.read(pairingProvider.notifier) as _Pairing;
    return (container, pairing, store);
  }

  testWidgets('a new device is added from the offer', (tester) async {
    final (_, pairing, _) = await show(tester);
    await tester.tap(find.text('Add'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(pairing.joined, [_tv.address]);
    expect(find.text('Connecting to Living room TV'), findsOneWidget);
  });

  testWidgets('one dismissed is never offered again', (tester) async {
    final (container, _, store) = await show(tester);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(store.saved!['dismissed'], ['tv']);
    container.invalidate(nearbyDismissalsProvider);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
  });

  testWidgets('one that asks shows its code, and giving up clears it', (
    tester,
  ) async {
    final (_, pairing, _) = await show(tester);
    expect(pairing.canAsk!(), isTrue);
    pairing.show(const PairingCompare('123456', 'Phone'));
    await tester.pumpAndSettle();
    expect(find.text('123 456'), findsOneWidget);
    expect(pairing.canAsk!(), isFalse);
    pairing.show(const PairingIdle());
    await tester.pumpAndSettle();
    expect(find.text('123 456'), findsNothing);
    expect(pairing.canAsk!(), isTrue);
  });

  testWidgets('nothing is offered or asked over a film', (tester) async {
    final (_, pairing, _) = await show(tester, enabled: false);
    expect(bar, findsNothing);
    expect(pairing.canAsk!(), isFalse);
  });
}
