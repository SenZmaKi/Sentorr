import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../../torrents/anime/episode_mapping.dart';
import '../../torrents/anime/file_identity.dart';
import '../models.dart';
import 'episode_file_identity.dart';

final _video = RegExp(
  r'\.(mkv|mp4|m4v|webm|avi|mov|ts|m2ts|wmv)$',
  caseSensitive: false,
);
final _extra = RegExp(r'\b(sample|trailer|featurette)\b', caseSensitive: false);

/// The file of a torrent that plays [item], or null when it has none.
/// [pack] says the torrent holds a whole season, so an episode must be
/// found by name rather than assumed to be its largest video.
TorrentStreamFile? playableFile(
  List<TorrentStreamFile> files,
  PlaybackItem item, {
  required bool pack,
  bool seriesPack = false,
  AnimeEpisodeMapping? episodeMapping,
}) {
  final videos = [
    for (final f in files)
      if (!f.isPadFile && f.length > 0 && _video.hasMatch(f.path)) f,
  ];
  // Prefer the feature over samples and extras bundled beside it.
  final features = videos
      .where((f) => !_extra.hasMatch(p.basenameWithoutExtension(f.path)))
      .toList();
  var pool = features.isEmpty && !pack ? videos : features;
  if (isProfiledAnimeEpisode(item.series?.id, item.season)) {
    pool = pool.where((file) => !isAnimeExtra(file.path)).toList();
  }
  if (episodeMapping != null &&
      !episodeMapping.appliesTo(item.series?.id, item.season, item.episode)) {
    return null;
  }
  if (item.isEpisode) {
    final named = pool
        .where(
          (f) => EpisodeFileIdentity(
            f.path,
          ).matches(item, mapping: episodeMapping, requireSeason: seriesPack),
        )
        .toList();
    if (named.isNotEmpty || pack) {
      pool = named;
    } else {
      // An opaque name may rely on the release identity; an explicit different
      // episode/season must never inherit it, even for a single video.
      pool = pool
          .where(
            (f) =>
                !EpisodeFileIdentity(f.path)
                    .contradicts(item, mapping: episodeMapping),
          )
          .toList();
    }
  }
  if (pool.isEmpty) return null;
  return pool.reduce((a, b) => b.length > a.length ? b : a);
}
