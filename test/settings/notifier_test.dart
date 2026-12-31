import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:torrent_stream/torrent_stream.dart';
import 'package:sentorr/shared/net/cache_tiers.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

void main() {
  late Directory root;
  late ProviderContainer container;
  late NetworkClient network;
  late SettingsRepository repository;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr_settings');
    repository = SettingsRepository(
      JsonFileStore(File('${root.path}/settings.json')),
    );
    network = NetworkClient(logging: false);
    container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repository),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        networkClientProvider.overrideWithValue(network),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await network.close();
    await root.delete(recursive: true);
  });

  test('quick successive updates each build on the one before', () async {
    final notifier = container.read(settingsProvider.notifier);
    await Future.wait([
      notifier.update(
        (s) => s.copyWith(smart: s.smart.copyWith(enabled: true)),
      ),
      notifier.update(
        (s) => s.copyWith(backup: s.backup.copyWith(intervalMinutes: 15)),
      ),
    ]);
    final state = container.read(settingsProvider);
    expect(state.smart.enabled, isTrue);
    expect(state.backup.intervalMinutes, 15);
    final saved = await repository.load();
    expect(saved.smart.enabled, isTrue);
    expect(saved.backup.intervalMinutes, 15);
  });

  test('a rejected update leaves state alone and later ones apply', () async {
    final notifier = container.read(settingsProvider.notifier);
    await expectLater(
      notifier.update((s) => s.copyWith(imageCacheMaxBytes: -1)),
      throwsArgumentError,
    );
    expect(container.read(settingsProvider).imageCacheMaxBytes, isNonNegative);
    await notifier.update(
      (s) => s.copyWith(
        cache: s.cache.withTtl(CacheTier.values.first, 7).withMaxBytes(1234),
      ),
    );
    expect(network.ttls(CacheTier.values.first), const Duration(minutes: 7));
    expect(network.maxCacheBytes, 1234);
  });

  test('reset restores defaults but keeps the theme', () async {
    final notifier = container.read(settingsProvider.notifier);
    await notifier.save(
      const AppSettings(
        themeMode: ThemeMode.dark,
        smart: SmartDownloadSettings(enabled: true),
      ),
    );
    await notifier.reset();
    final state = container.read(settingsProvider);
    expect(state.themeMode, ThemeMode.dark);
    expect(state.smart.enabled, isFalse);
  });

  test(
    'reset never moves torrents off a VPN or proxy, or evicts any',
    () async {
      const proxy = ProxySettings(
        kind: TorrentProxyKind.socks5,
        host: '10.0.0.5',
        port: 1080,
      );
      final notifier = container.read(settingsProvider.notifier);
      await notifier.save(
        const AppSettings(
          network: NetworkSettings(
            networkInterface: 'utun4',
            proxy: proxy,
            dht: false,
          ),
          streaming: StreamingSettings(torrentBudgetBytes: 50 << 30),
        ),
      );
      await notifier.reset();
      final state = container.read(settingsProvider);
      expect(state.network.networkInterface, 'utun4');
      expect(state.network.proxy.toJson(), proxy.toJson());
      expect(state.network.dht, isTrue);
      expect(state.streaming.torrentBudgetBytes, 50 << 30);
    },
  );
}
