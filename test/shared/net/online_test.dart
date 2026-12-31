import 'dart:io';
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/net/mobile_data.dart';
import 'package:sentorr/shared/net/online.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding answers every request with 400; these need real sockets.
  HttpOverrides.global = null;

  test('is assumed online and follows each check', () async {
    var reachable = false;
    final container = ProviderContainer(
      overrides: [
        internetProbeProvider.overrideWithValue(() async => reachable),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(onlineProvider), isTrue);
    await container.read(onlineProvider.notifier).check();
    expect(container.read(onlineProvider), isFalse);

    reachable = true;
    await container.read(onlineProvider.notifier).check();
    expect(container.read(onlineProvider), isTrue);
  });

  test('a request that gets no answer prompts a check', () async {
    var probes = 0;
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    final container = ProviderContainer(
      overrides: [
        networkFailuresProvider.overrideWithValue(network.networkFailures),
        internetProbeProvider.overrideWithValue(() async {
          probes++;
          return false;
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(onlineProvider);
    expect(probes, 0);

    // Nothing listens on port 9 of this machine.
    await expectLater(
      network.dio.get<void>('http://127.0.0.1:9/'),
      throwsA(anything),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(probes, 1);
    expect(container.read(onlineProvider), isFalse);
  });

  test('losing a link is checked without waiting for a request', () async {
    final links = StreamController<List<ConnectivityResult>>();
    addTearDown(links.close);
    var probes = 0;
    final container = ProviderContainer(
      overrides: [
        connectionKindsProvider.overrideWith((ref) => links.stream),
        internetProbeProvider.overrideWithValue(() async {
          probes++;
          return false;
        }),
      ],
    );
    addTearDown(container.dispose);
    checkOnLinkChange(container);
    Future<void> report(ConnectivityResult kind) async {
      links.add([kind]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    await report(ConnectivityResult.wifi);
    await report(ConnectivityResult.wifi);
    expect(probes, 0);
    await report(ConnectivityResult.none);
    expect(probes, 1);
    expect(container.read(onlineProvider), isFalse);
  });
}
