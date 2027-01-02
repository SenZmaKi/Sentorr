import 'package:torrent_stream/torrent_stream.dart';
import 'package:dio/dio.dart';

import '../../sync/payload.dart';
import '../../torrents/resolution_models.dart';
import '../models.dart';
import 'torrent_file_key.dart';

/// What the viewer has of an item offline, so playback skips the search.
sealed class OfflineSource {
  const OfflineSource();
}

/// The finished file on disk.
class LocalFile extends OfflineSource {
  const LocalFile(this.path, {this.transfers, this.fileKey});
  final String path;

  /// The torrent's file it was downloaded from.
  final String? fileKey;

  /// The existing download keeps sharing while the player reads from disk.
  final Stream<TorrentStreamState>? transfers;
}

/// A finished download whose file is no longer on disk. Playback stops on it
/// so the viewer chooses between recovering and streaming.
class MissingFile extends OfflineSource {
  const MissingFile(this.path);
  final String path;
}

/// A download in progress: stream its torrent's file, sharing the transfer.
class DownloadTorrent extends OfflineSource {
  const DownloadTorrent(this.torrent, this.fileIndex);
  final TorrentCandidate torrent;
  final int fileIndex;
}

/// A retained stream whose episode selection can predate the cache index.
class CachedPlayback extends OfflineSource {
  const CachedPlayback(this.torrent, this.fileIndex);
  final TorrentCandidate torrent;
  final int? fileIndex;
}

/// One of the subtitle files a paired device has beside a download.
typedef PeerSubtitle = ({String label, List<int> bytes});

/// A finished download on a paired device, served over the local network.
class PeerFile extends OfflineSource {
  const PeerFile(
    this.url,
    this.deviceName, {
    this.buffered = false,
    this.captionData,
    this.captionTitle,
    this.captionsEnabled,
    this.available,
    this.linked,
    this.subtitles,
    this.torrent,
    this.fileIndex,
    this.cached,
    this.origin,
  });

  /// Loopback; the proxy behind it reaches the device.
  final Uri url;
  final String deviceName;
  final bool buffered;

  /// Re-probes the exact source using the latest discovered address.
  final Future<bool> Function()? available;

  /// Whether the device is in touch right now, without asking it anything.
  final bool Function()? linked;

  /// Fetches the subtitle files beside it on that device.
  final Future<List<PeerSubtitle>> Function()? subtitles;
  final TorrentCandidate? torrent;
  final int? fileIndex;

  /// This device's kept stream of the item, passed over for the device's
  /// finished file; recovery continues from it before any torrent.
  final CachedPlayback? cached;

  /// Captions that came along with a move, kept with this source for peer retries.
  final String? captionData, captionTitle;
  final bool? captionsEnabled;

  /// The device it is on and what it offered, to pass on when playback moves.
  final ({String deviceId, PeerMedia media})? origin;

  String? get fileKey => switch ((torrent, fileIndex)) {
    (final torrent?, final index?) => torrentFileKey(
      torrent.release.infoHash,
      index,
    ),
    _ => null,
  };

  PeerFile withCached(CachedPlayback? cached) => PeerFile(
    url,
    deviceName,
    buffered: buffered,
    available: available,
    linked: linked,
    subtitles: subtitles,
    torrent: torrent,
    fileIndex: fileIndex,
    cached: cached,
    origin: origin,
    captionData: captionData,
    captionTitle: captionTitle,
    captionsEnabled: captionsEnabled,
  );

  PeerFile withCaption({String? data, String? title, bool? enabled}) =>
      PeerFile(
        url,
        deviceName,
        buffered: buffered,
        available: available,
        linked: linked,
        subtitles: subtitles,
        torrent: torrent,
        fileIndex: fileIndex,
        cached: cached,
        origin: origin,
        captionData: data,
        captionTitle: title,
        captionsEnabled: enabled,
      );
}

typedef OfflineLookup = OfflineSource? Function(PlaybackItem item);

/// This device's kept stream of an item, if any.
typedef CachedLookup = Future<OfflineSource?> Function(PlaybackItem item);

/// Refreshes and verifies a peer offer, excluding sources already tried.
typedef PeerLookup = Future<PeerFile?> Function(
  PlaybackItem item,
  Set<Uri> excluded,
);

/// Finds what the viewer already has of an item, then torrents unless
/// `search` is off because one is already known.
typedef PlaybackDiscovery =
    Future<({OfflineSource? source, TorrentResolution? torrents})> Function(
      PlaybackItem item,
      CancelToken cancel, {
      bool search,
    });
