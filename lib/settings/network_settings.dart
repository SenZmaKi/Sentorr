import 'package:logging/logging.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'json.dart';

final _log = Logger('sentorr.settings');

/// The one torrent session's limits and peer discovery, shared by streams
/// and downloads.
class NetworkSettings {
  const NetworkSettings({
    this.downloadLimitBytesPerSecond = 0,
    this.uploadLimitBytesPerSecond = 0,
    this.maxConnections = 200,
    this.utp = true,
    this.dht = true,
    this.lsd = true,
    this.upnp = true,
    this.natPmp = true,
    this.proxy = const ProxySettings(),
    this.networkInterface,
  });

  /// Zero means unlimited.
  final int downloadLimitBytesPerSecond, uploadLimitBytesPerSecond;
  final int maxConnections;

  /// Also reach peers over uTP, not only TCP.
  final bool utp;

  /// Peer discovery: the distributed hash table, the local network, and
  /// opening a port on the router.
  final bool dht, lsd, upnp, natPmp;

  final ProxySettings proxy;

  /// The device all torrent traffic is bound to, usually a VPN's, e.g.
  /// `utun4` or `wg0`. Null uses any. [unreadableInterface] when the saved
  /// one could not be read, so nothing connects until one is chosen.
  final String? networkInterface;

  /// A device name that never exists: bound to it, torrents stay offline
  /// rather than leave through an interface the viewer did not choose.
  static const unreadableInterface = 'sentorr-unread';

  bool get interfaceUnreadable => networkInterface == unreadableInterface;

  /// Torrent traffic is held back until the viewer picks the route again.
  bool get routeUnreadable => interfaceUnreadable || proxy.unreadable;

  NetworkSettings copyWith({
    int? downloadLimitBytesPerSecond,
    int? uploadLimitBytesPerSecond,
    int? maxConnections,
    bool? utp,
    bool? dht,
    bool? lsd,
    bool? upnp,
    bool? natPmp,
    ProxySettings? proxy,
    String? networkInterface,
    bool anyInterface = false,
  }) => NetworkSettings(
    downloadLimitBytesPerSecond:
        downloadLimitBytesPerSecond ?? this.downloadLimitBytesPerSecond,
    uploadLimitBytesPerSecond:
        uploadLimitBytesPerSecond ?? this.uploadLimitBytesPerSecond,
    maxConnections: maxConnections ?? this.maxConnections,
    utp: utp ?? this.utp,
    dht: dht ?? this.dht,
    lsd: lsd ?? this.lsd,
    upnp: upnp ?? this.upnp,
    natPmp: natPmp ?? this.natPmp,
    proxy: proxy ?? this.proxy,
    networkInterface: anyInterface
        ? null
        : networkInterface ?? this.networkInterface,
  );

  /// [legacy] is the streaming settings these limits used to live in.
  factory NetworkSettings.fromJson(
    Map<String, dynamic> json, {
    Map<String, dynamic> legacy = const {},
  }) {
    const d = NetworkSettings();
    return NetworkSettings(
      downloadLimitBytesPerSecond: jsonInt(
        json['downloadLimitBytesPerSecond'] ??
            legacy['downloadLimitBytesPerSecond'],
        d.downloadLimitBytesPerSecond,
      ),
      uploadLimitBytesPerSecond: jsonInt(
        json['uploadLimitBytesPerSecond'],
        d.uploadLimitBytesPerSecond,
      ),
      maxConnections: jsonInt(
        json['maxConnections'],
        d.maxConnections,
        min: 10,
        max: 2000,
      ),
      utp: jsonBool(json['utp'] ?? legacy['utp'], d.utp),
      dht: jsonBool(json['dht'], d.dht),
      lsd: jsonBool(json['lsd'], d.lsd),
      upnp: jsonBool(json['upnp'], d.upnp),
      natPmp: jsonBool(json['natPmp'], d.natPmp),
      proxy: ProxySettings.fromJson(jsonObject(json['proxy'])),
      networkInterface: switch (json['networkInterface']) {
        final String name when name.trim().isNotEmpty => name.trim(),
        null || String() => null,
        final other => _unrouted(
          'network interface',
          other,
          unreadableInterface,
        ),
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'downloadLimitBytesPerSecond': downloadLimitBytesPerSecond,
    'uploadLimitBytesPerSecond': uploadLimitBytesPerSecond,
    'maxConnections': maxConnections,
    'utp': utp,
    'dht': dht,
    'lsd': lsd,
    'upnp': upnp,
    'natPmp': natPmp,
    'proxy': proxy.toJson(),
    'networkInterface': networkInterface,
  };
}

/// A proxy for torrent traffic. Credentials live in the system keychain
/// outside debug builds; see `SettingsRepository`.
class ProxySettings {
  const ProxySettings({
    this.kind = TorrentProxyKind.none,
    this.host = '',
    this.port = 1080,
    this.username = '',
    this.password = '',
    this.unreadableKind,
  });

  final TorrentProxyKind kind;

  /// The saved kind this version cannot read, e.g. from a newer version.
  /// Kept and saved back, and torrents are held back until a kind is
  /// chosen: going direct could expose a viewer who relies on the proxy.
  final Object? unreadableKind;

  bool get unreadable => unreadableKind != null;
  final String host;
  final int port;
  final String username, password;

  bool get enabled => kind != TorrentProxyKind.none;

  /// An unreadable kind routes through a proxy that can never resolve
  /// (RFC 2606 `.invalid`), so connections fail rather than go direct.
  TorrentProxy get engine => unreadable
      ? const TorrentProxy(
          kind: TorrentProxyKind.socks5,
          host: 'unreadable-proxy.invalid',
          port: 1,
        )
      : TorrentProxy(
          kind: kind,
          host: host,
          port: port,
          username: username,
          password: password,
        );

  ProxySettings copyWith({
    TorrentProxyKind? kind,
    String? host,
    int? port,
    String? username,
    String? password,
  }) => ProxySettings(
    kind: kind ?? this.kind,
    host: host ?? this.host,
    port: port ?? this.port,
    username: username ?? this.username,
    password: password ?? this.password,
    // Choosing a kind settles what could not be read.
    unreadableKind: kind == null ? unreadableKind : null,
  );

  factory ProxySettings.fromJson(Map<String, dynamic> json) {
    const d = ProxySettings();
    String text(Object? value) => value is String ? value : '';
    final saved = json['kind'];
    final kind = saved == null
        ? d.kind
        : TorrentProxyKind.values.where((v) => v.name == saved).firstOrNull;
    return ProxySettings(
      kind: kind ?? d.kind,
      unreadableKind: kind == null
          ? _unrouted('proxy kind', saved, saved)
          : null,
      host: text(json['host']).trim(),
      port: jsonInt(json['port'], d.port, min: 1, max: 65535),
      username: text(json['username']),
      password: text(json['password']),
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': unreadableKind ?? kind.name,
    'host': host,
    'port': port,
    'username': username,
    'password': password,
  };
}

/// Fails closed: a viewer relying on a proxy or VPN must not silently go
/// direct, so torrents stay offline until the route is chosen again.
T _unrouted<T>(String what, Object? value, T blocked) {
  _log.warning(
    'Unreadable saved $what "$value"; torrents stay offline until it is '
    'chosen again in settings',
  );
  return blocked;
}
