import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/client.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/household.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/naming.dart';
import 'package:sentorr/sync/pairing.dart';
import 'package:sentorr/sync/service.dart';

import 'harness.dart';

Set<String> _trusted(ProviderContainer c) => {
  for (final d in c.read(devicesProvider).paired) d.id,
};

bool _linked(ProviderContainer a, ProviderContainer b) =>
    a.read(syncServiceProvider).isLinked(idOf(b));

DevicesNotifier _devices(ProviderContainer c) =>
    c.read(devicesProvider.notifier);

HouseholdRoster _roster(ProviderContainer c) =>
    HouseholdRoster.of(c.read(devicesProvider));

void main() {
  Future<(ProviderContainer, ProviderContainer, ProviderContainer)>
  household() async {
    final phone = await syncDevice('Phone'),
        laptop = await syncDevice('Laptop');
    final tv = await syncDevice('TV');
    await pair(laptop, phone);
    await until(() => _linked(phone, laptop));
    await pair(tv, phone);
    await until(() => _trusted(laptop).length == 2 && _trusted(tv).length == 2);
    return (phone, laptop, tv);
  }

  test('a device paired with one is paired with all, and connects', () async {
    final (_, laptop, tv) = await household();
    expect(_trusted(tv), contains(idOf(laptop)));
    await until(() => _linked(laptop, tv));
  });

  test('one removed anywhere is out everywhere, and trusts no one', () async {
    final (phone, laptop, tv) = await household();
    await until(() => _linked(laptop, tv));
    await laptop.read(syncServiceProvider).unpair(idOf(tv));
    await until(() => _trusted(phone).length == 1 && _trusted(tv).isEmpty);
    expect(_trusted(phone), {idOf(laptop)});
    await expectLater(
      tv
          .read(syncServiceProvider)
          .client
          .open(
            addressOf(phone),
            phone.read(devicesProvider).identity.fingerprint,
            '/v1/library',
          ),
      throwsA(isA<PeerException>()),
    );
    // Added again, it stays: the removal is older.
    await pair(phone, tv);
    await until(
      () => _trusted(laptop).contains(idOf(tv)) && _trusted(tv).length == 2,
    );
    expect(_trusted(tv), {idOf(phone), idOf(laptop)});
  });

  test('a member that was away cannot bring a removed one back', () async {
    final (phone, laptop, tv) = await household();
    final stale = _roster(laptop);
    await _devices(phone).remove(idOf(tv));
    await _devices(phone).merge(stale, from: idOf(laptop));
    expect(_trusted(phone), {idOf(laptop)});
  });

  test('a removed device says nothing of the household any more', () async {
    final (phone, laptop, tv) = await household();
    final saying = HouseholdRoster(
      devices: const [],
      removed: {idOf(laptop): stampAfter(0) + 1000000},
    );
    await _devices(phone).remove(idOf(tv));
    await _devices(phone).merge(saying, from: idOf(tv));
    expect(_trusted(phone), {idOf(laptop)});
  });

  test('who was removed survives a restart', () {
    final saved = Household.fromJson(
      const Household(joined: 4, removed: {'tv': 9}).toJson(),
    );
    expect(saved.joined, 4);
    expect(saved.removed, {'tv': 9});
    final device = PairedDevice(
      id: 'a',
      name: 'A',
      certificatePem: '',
      pairedAt: DateTime(2026),
      stamp: 7,
    );
    expect(PairedDevice.fromJson(device.toJson())!.stamp, 7);
  });

  group('a device that asks', () {
    test('needs someone there to answer, and both to confirm', () async {
      final tv = await syncDevice('TV'), phone = await syncDevice('Phone');
      final asked = tv.read(pairingProvider.notifier);
      final asking = phone.read(pairingProvider.notifier);
      await asking.join(addressOf(tv));
      expect(phone.read(pairingProvider), isA<PairingFailed>());

      asked.canAsk = () => true;
      await asking.join(addressOf(tv));
      final here = tv.read(pairingProvider) as PairingCompare;
      expect((phone.read(pairingProvider) as PairingCompare).code, here.code);
      expect(_trusted(tv), isEmpty);
      await asked.decide(true);
      await asking.decide(true);
      await until(() => _trusted(tv).isNotEmpty && _trusted(phone).isNotEmpty);
    });

    test('is not heard for ever once turned down', () async {
      final tv = await syncDevice('TV'), phone = await syncDevice('Phone');
      final asked = tv.read(pairingProvider.notifier)..canAsk = () => true;
      final asking = phone.read(pairingProvider.notifier);
      for (var i = 0; i < 3; i++) {
        await asking.join(addressOf(tv));
        expect(tv.read(pairingProvider), isA<PairingCompare>());
        asked.close();
      }
      await asking.join(addressOf(tv));
      expect(tv.read(pairingProvider), isA<PairingIdle>());
      // Pairing from here still works.
      await pair(tv, phone);
    });
  });

  test('a model code is no name for a television', () {
    for (final code in ['sdk_google_atv64_arm64', 'AFTMM', '55PUS8507/12']) {
      expect(tvName(code), 'TV', reason: code);
    }
    for (final name in ['Living room', 'BRAVIA 4K UR2', 'BEDROOM', 'TV2']) {
      expect(tvName(name), name);
    }
  });
}
