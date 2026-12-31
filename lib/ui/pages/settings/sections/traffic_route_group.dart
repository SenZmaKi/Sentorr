import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../../torrents/route_status.dart';
import '../../../components/buttons.dart';
import '../../../shared/theme/theme.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import '../settings_validation.dart';
import '../text_setting_field.dart';
import 'device_picker.dart';

/// The proxy and VPN interface all torrent traffic goes through.
/// Proxy details apply together, as torrents stop behind a half-filled one.
class TrafficRouteGroup extends ConsumerStatefulWidget {
  const TrafficRouteGroup({super.key});

  @override
  ConsumerState<TrafficRouteGroup> createState() => _TrafficRouteGroupState();
}

class _TrafficRouteGroupState extends ConsumerState<TrafficRouteGroup> {
  static const _kindLabels = {
    TorrentProxyKind.none: 'None',
    TorrentProxyKind.socks5: 'SOCKS5',
    TorrentProxyKind.socks4: 'SOCKS4',
    TorrentProxyKind.http: 'HTTP',
  };

  /// Edits not applied yet; null while the saved proxy shows.
  _ProxyDraft? _draft;

  /// What the last test found, until something changes.
  String? _tested;
  bool _testing = false;

  void _edit(void Function(_ProxyDraft) change) => setState(() {
    final draft = _draft ??= _ProxyDraft(
      ref.read(settingsProvider).network.proxy,
    );
    change(draft);
    _tested = null;
  });

  Future<void> _save(ProxySettings proxy) async {
    await ref
        .read(settingsProvider.notifier)
        .update((a) => a.copyWith(network: a.network.copyWith(proxy: proxy)));
    if (!mounted) return;
    setState(() {
      _draft = null;
      _tested = null;
    });
  }

  void _chooseKind(TorrentProxyKind kind) {
    if (kind != TorrentProxyKind.none) return _edit((d) => d.kind = kind);
    // Going direct is chosen outright; the details stay for next time.
    final saved = ref.read(settingsProvider).network.proxy;
    _save(saved.copyWith(kind: kind));
  }

  void _apply(_ProxyDraft draft) => _save(draft.settings);

  Future<void> _test(_ProxyDraft draft) async {
    final proxy = draft.settings;
    setState(() => _testing = true);
    final found = await ref.read(proxyCheckProvider)(proxy.host, proxy.port);
    if (!mounted) return;
    setState(() {
      _testing = false;
      final now = _draft;
      if (now != null && (now.host != proxy.host || now.port != draft.port)) {
        return;
      }
      final at = '${proxy.host}:${proxy.port}';
      _tested = found ? '$at answers' : 'Nothing answers at $at';
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(settingsProvider.select((s) => s.network));
    final proxy = n.proxy;
    final notifier = ref.read(settingsProvider.notifier);
    void edit(NetworkSettings Function(NetworkSettings) change) =>
        notifier.update((a) => a.copyWith(network: change(a.network)));
    final draft = _draft ?? _ProxyDraft(proxy);
    return SettingsGroup(
      title: 'Proxy and VPN',
      description: 'Route torrent traffic; catalog and search are unaffected',
      children: [
        SettingsTile(
          icon: Icons.vpn_lock_outlined,
          title: 'VPN interface',
          subtitle: n.interfaceUnreadable
              ? 'The saved interface was unreadable; torrents are blocked '
                    'until you choose one'
              : n.networkInterface == null
              ? 'Torrents use any connection'
              : 'Torrents stop while ${n.networkInterface} is down',
          keywords:
              'vpn interface bind kill switch leak network adapter privacy',
          trailing: DevicePicker(
            selected: n.networkInterface,
            onChanged: (name) => edit(
              (n) => name == null
                  ? n.copyWith(anyInterface: true)
                  : n.copyWith(networkInterface: name),
            ),
          ),
        ),
        SettingsTile(
          icon: Icons.shield_outlined,
          title: 'Proxy',
          subtitle: proxy.unreadable
              ? 'The saved proxy type was unreadable; torrents are blocked '
                    'until you choose one'
              : proxy.enabled
              ? 'Torrents stop while the proxy is unreachable'
              : _draft != null
              ? 'Connecting directly until you apply the details below'
              : 'Connect to peers directly',
          keywords:
              'socks socks5 socks4 http vpn privacy host server address port '
              'username password login authentication test',
          trailing: ChoiceField<TorrentProxyKind>(
            value: draft.kind,
            options: TorrentProxyKind.values,
            labelOf: (k) => _kindLabels[k]!,
            semanticLabel: 'Proxy type',
            onChanged: _chooseKind,
          ),
        ),
        if (draft.kind != TorrentProxyKind.none) ...[
          SettingsTile(
            icon: Icons.dns_outlined,
            title: 'Proxy host',
            subtitle: 'Hostname or IP address',
            keywords: 'proxy server address',
            trailing: TextSettingField(
              value: draft.host,
              hint: 'e.g. 127.0.0.1',
              semanticLabel: 'Proxy host',
              validator: validateProxyHost,
              onEdited: (v) => _edit((d) => d.host = v),
            ),
          ),
          SettingsTile(
            icon: Icons.numbers_rounded,
            title: 'Proxy port',
            keywords: 'proxy port',
            trailing: TextSettingField(
              value: draft.port,
              semanticLabel: 'Proxy port',
              validator: validatePort,
              onEdited: (v) => _edit((d) => d.port = v),
            ),
          ),
          SettingsTile(
            icon: Icons.person_outline_rounded,
            title: 'Proxy username',
            subtitle: 'Leave blank if the proxy needs no login',
            keywords: 'proxy login authentication user',
            trailing: TextSettingField(
              value: draft.username,
              semanticLabel: 'Proxy username',
              onEdited: (v) => _edit((d) => d.username = v),
            ),
          ),
          if (draft.kind != TorrentProxyKind.socks4)
            SettingsTile(
              icon: Icons.key_outlined,
              title: 'Proxy password',
              subtitle: 'Kept in the system keychain',
              keywords: 'proxy login authentication password',
              trailing: TextSettingField(
                value: draft.password,
                obscureText: true,
                semanticLabel: 'Proxy password',
                onEdited: (v) => _edit((d) => d.password = v),
              ),
            ),
          SettingsTile(
            icon: Icons.check_circle_outline_rounded,
            title: _draft == null ? 'Proxy in use' : 'Use this proxy',
            subtitle:
                draft.problem ??
                _tested ??
                (_draft == null
                    ? 'Test checks that something answers at its address'
                    : 'Nothing changes until you apply'),
            keywords: 'proxy apply test check',
            trailing: Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              children: [
                SButton(
                  label: 'Test',
                  loading: _testing,
                  onPressed: _testing || draft.problem != null
                      ? null
                      : () => _test(draft),
                ),
                if (_draft != null) ...[
                  SButton.ghost(
                    label: 'Discard',
                    onPressed: () => setState(() {
                      _draft = null;
                      _tested = null;
                    }),
                  ),
                  SButton.primary(
                    label: 'Apply',
                    onPressed: draft.problem != null
                        ? null
                        : () => _apply(draft),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Proxy details as typed, before they are applied together.
class _ProxyDraft {
  _ProxyDraft(ProxySettings p)
    : kind = p.kind,
      host = p.host,
      port = '${p.port}',
      username = p.username,
      password = p.password;

  TorrentProxyKind kind;
  String host, port, username, password;

  String? get problem => validateProxyHost(host) ?? validatePort(port);

  ProxySettings get settings => ProxySettings(
    kind: kind,
    host: host,
    port: int.parse(port),
    username: username,
    password: password,
  );
}
