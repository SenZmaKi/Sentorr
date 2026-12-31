import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/toggle.dart';
import '../settings_group.dart';

/// How the torrent session discovers and reaches peers.
class FindingPeersGroup extends ConsumerWidget {
  const FindingPeersGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(settingsProvider.select((s) => s.network));
    void edit(NetworkSettings Function(NetworkSettings) change) => ref
        .read(settingsProvider.notifier)
        .update((a) => a.copyWith(network: change(a.network)));
    Widget toggle(
      String label,
      bool value,
      NetworkSettings Function(bool) on,
    ) => SToggle(
      value: value,
      semanticLabel: label,
      onChanged: (v) => edit((_) => on(v)),
    );
    return SettingsGroup(
      title: 'Finding peers',
      description: 'Ways Sentorr reaches people sharing a torrent',
      children: [
        SettingsTile(
          icon: Icons.hub_outlined,
          title: 'Connect over uTP',
          subtitle: 'Reach more peers, including those behind routers',
          keywords: 'transport utp tcp peers protocol',
          trailing: toggle(
            'Connect over uTP',
            n.utp,
            (v) => n.copyWith(utp: v),
          ),
        ),
        SettingsTile(
          icon: Icons.public_rounded,
          title: 'Find peers without a tracker (DHT)',
          subtitle: 'Ask other peers who else has a torrent',
          keywords: 'distributed hash table dht trackerless discovery',
          trailing: toggle('DHT', n.dht, (v) => n.copyWith(dht: v)),
        ),
        SettingsTile(
          icon: Icons.router_outlined,
          title: 'Local network',
          subtitle: 'Find peers on the same network',
          keywords: 'lsd local service peer discovery lan',
          trailing: toggle(
            'Local peer discovery',
            n.lsd,
            (v) => n.copyWith(lsd: v),
          ),
        ),
        SettingsTile(
          icon: Icons.settings_ethernet_rounded,
          title: 'Open a port on the router',
          subtitle: 'Lets peers connect to you, through UPnP and NAT-PMP',
          keywords: 'upnp nat pmp port forwarding incoming firewall',
          trailing: toggle(
            'Open a port on the router',
            n.upnp && n.natPmp,
            (v) => n.copyWith(upnp: v, natPmp: v),
          ),
        ),
      ],
    );
  }
}
