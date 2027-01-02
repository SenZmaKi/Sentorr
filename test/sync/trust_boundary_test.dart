import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/client.dart';
import 'package:sentorr/sync/compatibility.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/exchange.dart';
import 'package:sentorr/sync/household.dart';
import 'package:sentorr/sync/identity.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/pairing.dart';
import 'package:sentorr/sync/pairing_code.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/repository.dart';
import 'package:sentorr/sync/server.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_imdb.dart';
import '../support/fake_sync.dart';
import 'harness.dart';

/// Saves block while [gate] is set, so tests can act mid-save.
class _GatedDevices extends MemoryDevices {
  Completer<void>? gate;
  final entered = StreamController<void>.broadcast();
  List<String> saved = [];

  @override
  Future<void> save(
    DeviceIdentity identity,
    List<PairedDevice> devices, [
    Household household = const Household(),
  ]) async {
    entered.add(null);
    if (gate case final g?) await g.future;
    saved = [for (final d in devices) d.id];
  }
}

PairedDevice _peer(String name) {
  final identity = DeviceIdentity.generate(name);
  return PairedDevice(
    id: identity.id,
    name: name,
    certificatePem: identity.certificatePem,
    pairedAt: DateTime.now(),
  );
}

ProviderContainer _devices(DevicesRepository repository) {
  final container = ProviderContainer(
    overrides: [
      devicesRepositoryProvider.overrideWithValue(repository),
      initialDevicesProvider.overrideWithValue((
        identity: DeviceIdentity.generate('Host'),
        devices: [],
      )),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('unpairing revokes before its removal is saved', () async {
    final repository = _GatedDevices();
    final container = _devices(repository);
    final notifier = container.read(devicesProvider.notifier);
    final peer = _peer('Peer');
    await notifier.add(peer);
    repository.gate = Completer();
    // An edit already saving must not bring it back either.
    final renaming = notifier.update(peer.id, (d) => d.copyWith(name: 'X'));
    await repository.entered.stream.first;
    final removal = notifier.remove(peer.id);
    expect(
      container.read(devicesProvider).byFingerprint(peer.fingerprint),
      isNull,
    );
    repository.gate!.complete();
    await renaming;
    await removal;
    expect(container.read(devicesProvider).byId(peer.id), isNull);
    expect(repository.saved, isEmpty);
  });

  test('pairing that ends while saving is undone', () async {
    final repository = _GatedDevices()..gate = Completer();
    final container = _devices(repository);
    var current = true;
    final peer = _peer('Peer');
    final adding = container
        .read(devicesProvider.notifier)
        .add(peer, valid: () => current);
    await repository.entered.stream.first;
    current = false;
    repository.gate!.complete();
    expect(await adding, false);
    expect(container.read(devicesProvider).byId(peer.id), isNull);
    expect(repository.saved, isEmpty);
  });

  test('unreadable paired certificates are skipped on load', () async {
    final dir = await Directory.systemTemp.createTemp('sentorr_devices');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/devices.json');
    final good = _peer('Good');
    final bad = {
      ..._peer('Bad').toJson(),
      'certificate':
          '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----',
    };
    final identity = DeviceIdentity.generate('Me');
    await file.writeAsString(
      jsonEncode({
        'version': 1,
        'identity': identity.toJson(),
        'devices': [good.toJson(), bad],
      }),
    );
    final loaded = await DevicesRepository(JsonFileStore(file)).load();
    expect(loaded.identity.id, identity.id);
    expect(loaded.devices.map((d) => d.id), [good.id]);
  });

  test('an exchange with an out-of-range revision is refused', () {
    Map<String, dynamic> exchange(int revision) => {
      ...SyncPayload(
        watch: WatchSnapshot([
          WatchEntry(
            title: fakeTitle(1),
            position: const Duration(minutes: 1),
            duration: const Duration(minutes: 90),
            updatedAt: DateTime.now(),
            revision: revision,
          ),
        ], {}),
        following: const FollowedSnapshot([], {}),
      ).toJson(),
      'library': const PeerLibrary().toJson(),
    };
    expect(SyncExchange.decode(exchange(5)).state.watch.entries, hasLength(1));
    expect(
      () => SyncExchange.decode(exchange(maxRevision + 1)),
      throwsFormatException,
    );
  });

  group('pairing steps', () {
    late ProviderContainer host;
    late PairingNotifier pairing;
    final joiner = DeviceIdentity.generate('Joiner');
    const from = (host: '10.0.0.2', port: 1),
        other = (host: '10.0.0.9', port: 1);
    const nonce = 'joiner-nonce';

    setUp(() async {
      host = await syncDevice('Host');
      pairing = host.read(pairingProvider.notifier)..open();
    });

    Map<String, dynamic> start({String? certificate}) => {
      'id': joiner.id,
      'name': 'Joiner',
      'certificate': certificate ?? joiner.certificatePem,
      'commitment': pairingCommitment(nonce),
    };

    test('are refused from another address than the joiner', () async {
      await pairing.hostStep('start', start(), from);
      await expectLater(
        pairing.hostStep('reveal', {'nonce': nonce}, other),
        throwsA(isA<SyncRefusal>()),
      );
      // The real joiner carries on undisturbed.
      await pairing.hostStep('reveal', {'nonce': nonce}, from);
      await expectLater(
        pairing.hostStep('confirm', {'accepted': false}, other),
        throwsA(isA<SyncRefusal>()),
      );
      expect(host.read(pairingProvider), isA<PairingCompare>());
    });

    test('refuse a certificate TLS could not load', () async {
      await expectLater(
        pairing.hostStep(
          'start',
          start(
            certificate:
                '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----',
          ),
          from,
        ),
        throwsA(isA<SyncRefusal>()),
      );
      expect(host.read(pairingProvider), isA<PairingOpen>());
    });

    test('a second confirmation cannot pair twice', () async {
      await pairing.hostStep('start', start(), from);
      await pairing.hostStep('reveal', {'nonce': nonce}, from);
      final first = pairing.hostStep('confirm', {'accepted': true}, from);
      await expectLater(
        pairing.hostStep('confirm', {'accepted': true}, from),
        throwsA(isA<SyncRefusal>()),
      );
      await pairing.decide(true);
      expect((await first)['accepted'], true);
    });
  });

  test('the server refuses oversized and unopened pairing bodies', () async {
    final host = await syncDevice('Host');
    final client = PeerClient(DeviceIdentity.generate('X'), port: () => 1);
    addTearDown(client.close);
    await expectLater(
      client.pair(addressOf(host), 'start', {'id': 'x'}),
      throwsA(
        isA<PeerException>().having(
          (e) => e.message,
          'message',
          'Not open for pairing',
        ),
      ),
    );
    host.read(pairingProvider.notifier).open();
    await expectLater(
      client.pair(addressOf(host), 'start', {
        'id': 'joiner',
        'name': 'Joiner',
        'certificate': DeviceIdentity.generate('J').certificatePem,
        'commitment': pairingCommitment('n'),
        'pad': 'x' * (128 << 10),
      }),
      // Refused unread: either the 400 or the connection closing mid-send.
      throwsA(isA<PeerException>()),
    );
    expect(host.read(pairingProvider), isA<PairingOpen>());
  });

  test('a timed-out call never sends its request late', () async {
    // A server whose hello answers only after the caller gave up.
    final identity = DeviceIdentity.generate('Slow');
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      identity.context(),
    );
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      if (request.uri.path != '/v1/hello') return request.response.close();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      try {
        request.response
          ..headers.set(compatibilityHeader, PeerCompatibility.current.header)
          ..write(PeerCompatibility.current.header);
        await request.response.close();
      } catch (_) {}
    });
    addTearDown(() => server.close(force: true));
    final client = PeerClient(DeviceIdentity.generate('Me'), port: () => 1);
    addTearDown(client.close);
    await expectLater(
      client.call(
        (host: '127.0.0.1', port: server.port),
        identity.fingerprint,
        '/v1/sync',
        body: const {'state': 1},
        timeout: const Duration(milliseconds: 200),
      ),
      throwsA(isA<TimeoutException>()),
    );
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(paths, ['/v1/hello']);
  });
}
