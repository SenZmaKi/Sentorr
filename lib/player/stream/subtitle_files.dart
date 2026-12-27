import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../../torrents/anime/episode_mapping.dart';
import '../../torrents/anime/file_identity.dart';
import '../models.dart';
import 'episode_file_identity.dart';

/// Keep sidecars scoped to the selected video, including episode packs and
/// Subs/<video name>/English.srt layouts. Large/non-text files are excluded.
List<TorrentStreamFile> subtitleFiles(
  List<TorrentStreamFile> files,
  TorrentStreamFile video,
  PlaybackItem item, {
  AnimeEpisodeMapping? episodeMapping,
}) {
  if (episodeMapping != null &&
      !episodeMapping.appliesTo(item.series?.id, item.season, item.episode)) {
    return [];
  }
  final stem = p.basenameWithoutExtension(video.path).toLowerCase();
  final singleVideo =
      files
          .where(
            (f) => RegExp(
              r'\.(mkv|mp4|m4v|webm|avi|mov|ts|m2ts|wmv)$',
              caseSensitive: false,
            ).hasMatch(f.path),
          )
          .length ==
      1;
  return files.where((f) {
    if (isProfiledAnimeEpisode(item.series?.id, item.season) &&
        isAnimeExtra(f.path)) {
      return false;
    }
    if (f.isPadFile ||
        f.length <= 0 ||
        f.length > 5 * 1024 * 1024 ||
        p.extension(f.path).toLowerCase() != '.srt') {
      return false;
    }
    final name = p.basenameWithoutExtension(f.path).toLowerCase();
    final folders = p.split(p.dirname(f.path)).map((s) => s.toLowerCase());
    final identity = EpisodeFileIdentity(f.path);
    if (item.isEpisode && identity.episodes.isNotEmpty) {
      return identity.matches(item, mapping: episodeMapping);
    }
    if (name == stem ||
        name.startsWith('$stem.') ||
        name.startsWith('$stem ') ||
        folders.contains(stem)) {
      return true;
    }
    final relative = p.relative(p.dirname(f.path), from: p.dirname(video.path));
    return singleVideo &&
        (relative == '.' ||
            ['subs', 'subtitles'].contains(relative.toLowerCase()));
  }).toList();
}
