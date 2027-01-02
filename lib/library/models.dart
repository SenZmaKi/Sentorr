import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../downloads/download_detail.dart';
import '../player/models.dart';
import '../torrents/anime/episode_mapping.dart';
import '../torrents/models.dart';
import '../watching/title_codec.dart';
import '../sync/device_kind.dart';

final _log = Logger('sentorr.library.models');

/// Who asked for a download, which decides who may delete it.
enum LibraryOrigin {
  /// The viewer; only they remove it.
  manual,

  /// Its series auto-downloads; trimmed by the series' keep limit.
  series,

  /// Smart downloads; deleted once watched or removed from the reserve.
  smart,
}

/// A movie or episode the viewer downloaded: which download holds it and
/// where its file lands. Keyed by the item's IMDb id.
class LibraryEntry {
  LibraryEntry({
    required this.item,
    required this.downloadId,
    required this.release,
    required this.fileIndex,
    required this.path,
    required this.addedAt,
    this.origin = LibraryOrigin.manual,
    this.reason,
    this.verifiedAt,
    this.bytes,
    this.subtitles,
  });

  final PlaybackItem item;
  final String downloadId;
  final TorrentRelease release;

  /// The item's file in [release], in torrent order.
  final int fileIndex;

  /// Where the finished file is, absolute.
  final String path;
  final DateTime addedAt;

  final LibraryOrigin origin;

  /// Why smart downloads picked it, e.g. `Next episode`.
  final String? reason;

  /// When every piece of the file last checked against its torrent. Null
  /// for files finished before checks existed or copied unchecked offline.
  final DateTime? verifiedAt;

  /// The file's full size, counted against the download budget before it
  /// finishes. Null for entries from before budgets.
  final int? bytes;

  /// Subtitle files saved beside [path] from its torrent, by name, to delete
  /// with it. Null until the torrent was looked at for any.
  final List<String>? subtitles;

  /// The torrent's save folder, which keeps its resume state: the title
  /// folder, above an episode's season folder. See [layoutFor].
  String get saveDirectory =>
      item.series == null ? p.dirname(path) : p.dirname(p.dirname(path));

  File get file => File(path);

  /// [path] relative to [saveDirectory], as the torrent names the file.
  String get savedName => p.relative(path, from: saveDirectory);

  /// The same download of the same file, whatever was learned about it since.
  bool sameFile(LibraryEntry? other) =>
      other != null &&
      other.id == id &&
      other.downloadId == downloadId &&
      other.infoHash == infoHash &&
      other.fileIndex == fileIndex &&
      other.path == path;

  /// Downloaded on its own rather than by the viewer.
  bool get automatic => origin != LibraryOrigin.manual;

  /// This entry, owned by [origin] instead.
  LibraryEntry owned(LibraryOrigin origin) => LibraryEntry(
    item: item,
    downloadId: downloadId,
    release: release,
    fileIndex: fileIndex,
    path: path,
    addedAt: addedAt,
    origin: origin,
    reason: origin == LibraryOrigin.smart ? reason : null,
    verifiedAt: verifiedAt,
    bytes: bytes,
    subtitles: subtitles,
  );

  /// This entry, its file found intact at [at].
  LibraryEntry verified(DateTime at) => LibraryEntry(
    item: item,
    downloadId: downloadId,
    release: release,
    fileIndex: fileIndex,
    path: path,
    addedAt: addedAt,
    origin: origin,
    reason: reason,
    verifiedAt: at,
    bytes: bytes,
    subtitles: subtitles,
  );

  /// This entry, with subtitle files [names] saved beside it.
  LibraryEntry withSubtitles(List<String> names) => LibraryEntry(
    item: item,
    downloadId: downloadId,
    release: release,
    fileIndex: fileIndex,
    path: path,
    addedAt: addedAt,
    origin: origin,
    reason: reason,
    verifiedAt: verifiedAt,
    bytes: bytes,
    subtitles: names,
  );

  String get id => item.id;
  String get infoHash => release.infoHash;

  Map<String, dynamic> toJson() => {
    'title': titleToJson(item.title),
    if (item.series case final s?) 'series': titleToJson(s),
    'season': item.season,
    'episode': item.episode,
    'download': downloadId,
    'release': releaseToJson(release),
    'file': fileIndex,
    'path': path,
    'addedAt': addedAt.toUtc().toIso8601String(),
    'origin': origin.name,
    // Read by versions before origins, which know series downloads only.
    'automatic': origin == LibraryOrigin.series,
    'reason': ?reason,
    'verifiedAt': ?verifiedAt?.toUtc().toIso8601String(),
    'bytes': ?bytes,
    'subtitles': ?subtitles,
  };

  /// Null when [json] is not an entry, so one bad record is skipped rather
  /// than failing the whole library's load.
  static LibraryEntry? fromJson(Object? json) {
    try {
      return _fromJson(json);
    } on TypeError catch (error) {
      _log.warning('Skipped a malformed library entry', error);
      return null;
    }
  }

  static LibraryEntry? _fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final title = titleFromJson(json['title']);
    final release = releaseFromJson(json['release']);
    final download = json['download'], file = json['file'];
    final path = json['path'];
    final at = DateTime.tryParse(_string(json['addedAt']) ?? '');
    if (title == null ||
        release == null ||
        download is! String ||
        file is! int ||
        path is! String ||
        at == null) {
      return null;
    }
    return LibraryEntry(
      item: PlaybackItem(
        title: title,
        series: titleFromJson(json['series']),
        season: _int(json['season']),
        episode: _int(json['episode']),
      ),
      downloadId: download,
      release: release,
      fileIndex: file,
      path: path,
      addedAt: at.toLocal(),
      origin:
          LibraryOrigin.values
              .where((o) => o.name == json['origin'])
              .firstOrNull ??
          (json['automatic'] == true
              ? LibraryOrigin.series
              : LibraryOrigin.manual),
      reason: _string(json['reason']),
      verifiedAt: DateTime.tryParse(_string(json['verifiedAt']) ?? '')
          ?.toLocal(),
      bytes: switch (_int(json['bytes'])) {
        final bytes? when bytes > 0 => bytes,
        _ => null,
      },
      subtitles: switch (json['subtitles']) {
        final List<Object?> names => [...names.whereType<String>()],
        _ => null,
      },
    );
  }
}

Map<String, dynamic> releaseToJson(TorrentRelease r) => {
  'source': r.source.name,
  'name': r.name,
  'infoHash': r.infoHash,
  'magnet': r.magnet.toString(),
  'torrentUrls': r.torrentUrls.map((url) => url.toString()).toList(),
  'seeders': r.seeders,
  'size': r.sizeBytes,
  'resolution': r.resolution,
  'uploadedAt': r.uploadedAt?.toUtc().toIso8601String(),
  'seasonPack': r.isSeasonPack,
  'seriesPack': r.isSeriesPack,
  if (r.episodeMapping case final mapping?) 'episodeMapping': mapping.toJson(),
};

/// Null when [json] is not a release. Also reads paired devices' libraries,
/// so a wrongly typed field never throws.
TorrentRelease? releaseFromJson(Object? json) {
  if (json is! Map<String, dynamic>) return null;
  final source = TorrentSourceId.values
      .where((s) => s.name == json['source'])
      .firstOrNull;
  final name = json['name'], hash = json['infoHash'];
  final magnet = switch (json['magnet']) {
    String value => Uri.tryParse(value),
    _ => null,
  };
  if (source == null || name is! String || hash is! String || magnet == null) {
    return null;
  }
  final mapping = AnimeEpisodeMapping.fromJson(json['episodeMapping']);
  if (json['episodeMapping'] != null && mapping == null) return null;
  final urls = json['torrentUrls'];
  return TorrentRelease(
    source: source,
    name: name,
    infoHash: hash,
    magnet: magnet,
    torrentUrls: [
      if (urls is List)
        for (final value in urls)
          if (value is String) ?Uri.tryParse(value),
    ],
    seeders: _int(json['seeders']) ?? 0,
    sizeBytes: _int(json['size']) ?? 0,
    resolution: _int(json['resolution']),
    uploadedAt: DateTime.tryParse(_string(json['uploadedAt']) ?? ''),
    isSeasonPack: json['seasonPack'] == true,
    isSeriesPack: json['seriesPack'] == true,
    episodeMapping: mapping,
  );
}

int? _int(Object? value) => value is int ? value : null;
String? _string(Object? value) => value is String ? value : null;

/// Where an item stands offline, for buttons and the player.
sealed class OfflineState {
  const OfflineState();
}

/// Not downloaded.
class NotDownloaded extends OfflineState {
  const NotDownloaded();
}

/// Finding a torrent and its file before the download is queued.
class Planning extends OfflineState {
  const Planning();
}

/// Queued, transferring or paused; [progress] is 0–1.
class Downloading extends OfflineState {
  const Downloading(
    this.entry, {
    required this.progress,
    required this.status,
    this.from,
    this.fromKind,
    this.detail,
  });
  final LibraryEntry entry;
  final double progress;
  final OfflineProgress status;

  /// The paired device a [OfflineProgress.copying] file comes from.
  final String? from;
  final DeviceKind? fromKind;

  /// Why it waits, or what it does besides fetching.
  final DownloadDetail? detail;
}

/// [copying] comes from a paired device rather than a torrent.
enum OfflineProgress { preparing, queued, downloading, paused, copying }

/// The file is on disk.
class Downloaded extends OfflineState {
  const Downloaded(this.entry);
  final LibraryEntry entry;
}

/// The download failed; it can be retried.
class DownloadFailed extends OfflineState {
  const DownloadFailed(
    this.entry,
    this.error, {
    this.resumable = false,
    this.partialBytes = 0,
  });
  final LibraryEntry entry;
  final String? error;

  /// Its download can go on from what arrived, rather than start over.
  final bool resumable;

  /// What arrived before it failed.
  final int partialBytes;
}
