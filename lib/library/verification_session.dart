import 'package:torrent_stream/torrent_stream.dart';

import '../downloads/models.dart';
import '../settings/network_settings.dart';

/// A verification session only hashes local files. Discovery stays off and
/// it listens on loopback; any tracker its torrent announces to still goes
/// through the viewer's proxy and network interface, never around them.
TorrentEngineSettings verificationSettingsOf(NetworkSettings network) =>
    TorrentEngineSettings(
      maxConnections: 1,
      transport: TorrentTransport.tcpOnly,
      enableDht: false,
      enableLsd: false,
      enableUpnp: false,
      enableNatPmp: false,
      listenInterfaces: '127.0.0.1:0',
      proxy: network.proxy.engine,
      networkInterface: network.networkInterface,
    );

/// Torrents another session may still be writing: a verification session
/// must not hash or save resume state for them meanwhile.
Set<String> activeTorrentHashes(Iterable<DownloadItem> downloads) => {
  for (final d in downloads)
    if (_active(d)) ?d.infoHash,
};

/// The unfinished downloads that keep [infoHash]'s files from being
/// verified. Paused ones do too: the engine still holds the torrent, and
/// may resume writing to it at any time.
List<DownloadItem> verificationBlockers(
  Iterable<DownloadItem> downloads,
  String infoHash,
) => [
  for (final d in downloads)
    if (_active(d) && d.infoHash == infoHash) d,
];

bool _active(DownloadItem d) =>
    !d.hasFinishedDownloading && !d.status.isTerminal;
