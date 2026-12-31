import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/torrents/network_interfaces.dart';
import 'package:sentorr/torrents/route_status.dart';
import 'package:torrent_stream/torrent_stream.dart' show TorrentProxyKind;

void main() {
  Future<String?> problem(
    NetworkSettings network, {
    List<String> devices = const [],
    bool proxyUp = false,
  }) async {
    final c = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(network: network),
        ),
        networkDeviceListProvider.overrideWithValue(
          () async => [
            for (final d in devices)
              (name: d, address: '10.0.0.2', likelyVpn: true),
          ],
        ),
        proxyCheckProvider.overrideWithValue((_, _) async => proxyUp),
      ],
    );
    addTearDown(c.dispose);
    c.listen(torrentRouteProblemProvider, (_, _) {});
    await pumpEventQueue();
    return c.read(torrentRouteProblemProvider);
  }

  const vpn = NetworkSettings(networkInterface: 'utun4');
  const proxy = NetworkSettings(
    proxy: ProxySettings(
      kind: TorrentProxyKind.socks5,
      host: 'proxy.example',
      port: 1080,
    ),
  );

  test('nothing is wrong on the normal connection', () async {
    expect(await problem(const NetworkSettings()), isNull);
  });

  test('a chosen VPN interface that is down is named', () async {
    expect(await problem(vpn), contains('utun4'));
    expect(await problem(vpn, devices: ['utun4']), isNull);
  });

  test('a proxy that does not answer is named', () async {
    expect(await problem(proxy), contains('proxy.example:1080'));
    expect(await problem(proxy, proxyUp: true), isNull);
  });
}
