import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/link/dial.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/service.dart';

import '../harness.dart';
import 'link_harness.dart';

void main() {
  test('devices are linked within a second of pairing', () async {
    final laptop = await syncDevice('Laptop'),
        phone = await syncDevice('Phone');
    await pair(laptop, phone);
    final clock = Stopwatch()..start();
    await until(() => linked(laptop, phone));
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    expect(hubOf(laptop).links[idOf(phone)]!.capabilities, isNotEmpty);
  });

  test('a dropped link comes back', () async {
    final (a, b) = await devicesById();
    await trustEachOther(a, b);
    await until(() => linked(a, b));
    for (var i = 0; i < 3; i++) {
      final before = linkTo(a, b);
      await before.close();
      expect(before.isOpen, isFalse);
      await until(() => linked(a, b) && linkTo(a, b) != before);
    }
  });

  test(
    'both dialling at once leaves one link, the same at both ends',
    () async {
      final (a, b) = await devicesById();
      await trustEachOther(a, b);
      for (var round = 0; round < 25; round++) {
        // Wakes make both dial in the same turn; the odd rounds stagger them.
        for (final link in [
          ...hubOf(a).links.values,
          ...hubOf(b).links.values,
        ]) {
          unawaited(link.close());
        }
        final first = round.isEven ? a : b, second = round.isEven ? b : a;
        hubOf(first).wake('test');
        final together = round % 4 < 2;
        if (!together) {
          await Future<void>.delayed(Duration(milliseconds: round));
        }
        hubOf(second).wake('test');
        await until(() => linked(a, b));
        await settled(a, b);
        final atA = linkTo(a, b), atB = linkTo(b, a);
        expect(atA.isOpen && atB.isOpen, isTrue, reason: 'round $round');
        expect(atA.dialledHere, isNot(atB.dialledHere));
        if (together) expect(atA.dialledHere, isTrue, reason: 'round $round');
        final got = atB.messages.first;
        atA.send(LiveRequest('round $round'));
        expect((await got as LiveRequest).topic, 'round $round');
      }
    },
  );

  test('a dead link does not block a genuine reconnect', () async {
    final (a, b) = await devicesById();
    final wire = await Wire.to(addressOf(b));
    await trust(b, a);
    await trust(a, b, address: wire.address);
    await until(() => linked(a, b));
    final dead = linkTo(a, b);
    expect(dead.dialledHere, isTrue);

    // Gone for the larger id only; the smaller hears nothing of it.
    wire.cutFarSide();
    await until(() => hubOf(b).links.isEmpty);
    expect(dead.isOpen, isTrue);
    await b
        .read(devicesProvider.notifier)
        .update(idOf(a), (d) => d.copyWith(address: addressOf(a)));
    hubOf(b).wake('test');
    await until(() => linked(a, b) && linkTo(a, b) != dead);
    expect(dead.isOpen, isFalse);
    expect(linkTo(a, b).dialledHere, isFalse);
  });

  test('a stranger is refused, and so is a wrong certificate', () async {
    final (a, b) = await devicesById();
    final stranger = await syncDevice('Stranger');
    LinkDial dial(ProviderContainer from, String fingerprint) => LinkDial(
      addressOf(a),
      identity: from.read(devicesProvider).identity,
      fingerprint: fingerprint,
      port: 1,
    );
    final mine = a.read(devicesProvider).identity.fingerprint;
    await trust(a, b);
    await expectLater(dial(stranger, mine).connect(), throwsA(anything));
    await expectLater(
      dial(b, stranger.read(devicesProvider).identity.fingerprint).connect(),
      throwsA(isA<HandshakeException>()),
    );
    expect(hubOf(a).links, isEmpty);
    expect(hubOf(stranger).links, isEmpty);
  });

  test('unpairing closes the link, and nothing sent after arrives', () async {
    final (a, b) = await devicesById();
    await trustEachOther(a, b);
    await until(() => linked(a, b));
    await settled(a, b);
    final atA = linkTo(a, b), atB = linkTo(b, a);
    final got = <LinkMessage>[];
    atA.messages.listen(got.add);
    atB.send(const LiveRequest('before'));
    await until(() => got.length == 1);
    // On its way, or already here, as the pairing ends.
    for (var i = 0; i < 50; i++) {
      atB.send(LiveRequest('after $i'));
    }
    await a.read(syncServiceProvider).unpair(idOf(b));
    expect(atA.isOpen, isFalse);
    await until(() => hubOf(b).links.isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(got, hasLength(1));
    expect(hubOf(a).links, isEmpty);
    expect(hubOf(b).links, isEmpty);
  });

  test('a burst keeps its order, and the clocks agree', () async {
    final (a, b) = await devicesById();
    await trustEachOther(a, b);
    await until(() => linked(a, b));
    await settled(a, b);
    final atA = linkTo(a, b), atB = linkTo(b, a);
    final topics = atB.messages
        .take(2000)
        .map((m) => (m as LiveRequest).topic)
        .toList();
    for (var i = 0; i < 2000; i++) {
      atA.send(LiveRequest('$i'));
    }
    expect(await topics, [for (var i = 0; i < 2000; i++) '$i']);

    await until(() => atA.clockOffset != null && atB.clockOffset != null);
    // One process, so the true offset is there to compare with.
    final truth = hubOf(b).now - hubOf(a).now;
    const near = Duration(milliseconds: 20);
    expect((atA.clockOffset! - truth).abs(), lessThan(near));
    expect((atB.clockOffset! + truth).abs(), lessThan(near));
  });

  test('a restarted device is linked from its saved address', () async {
    final (a, b) = await devicesById();
    await trustEachOther(a, b);
    await until(() => linked(a, b));
    final kept = b.read(devicesProvider);
    await b.read(syncServiceProvider).close();
    await until(() => hubOf(a).links.isEmpty);
    final again = await syncDevice('Two', restarted: kept);
    final clock = Stopwatch()..start();
    await until(() => linked(a, again));
    expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
  });
}
