import 'package:path/path.dart' as p;

import '../../torrents/anime/episode_mapping.dart';
import '../../torrents/release_metadata.dart';
import '../models.dart';

final _leading = RegExp(
  r'^\s*(?:ep?\s*)?(\d{1,4})(?!\d)',
  caseSensitive: false,
);

class EpisodeFileIdentity {
  EpisodeFileIdentity(String path) : label = p.basenameWithoutExtension(path) {
    final name = ReleaseMetadata.parse(label);
    hasFilenameSeason = name.seasons.isNotEmpty;
    episodes = name.episodes.isNotEmpty
        ? name.episodes
        : [?int.tryParse(_leading.firstMatch(label)?[1] ?? '')];
    seasons = name.seasons.isNotEmpty
        ? name.seasons
        : p
                  .split(p.dirname(path))
                  .reversed
                  .map((folder) => ReleaseMetadata.parse(folder).seasons)
                  .where((s) => s.isNotEmpty)
                  .firstOrNull ??
              <int>[];
  }
  final String label;
  late final List<int> episodes, seasons;
  late final bool hasFilenameSeason;

  bool matches(
    PlaybackItem item, {
    AnimeEpisodeMapping? mapping,
    bool requireSeason = false,
  }) {
    if (mapping != null) {
      return mapping.appliesTo(item.series?.id, item.season, item.episode) &&
          mapping.matchesNumbers(
            seasons,
            episodes,
            item.episode!,
            label: label,
            seasonFromFolder: !hasFilenameSeason,
            requireSeason:
                requireSeason && mapping.numbering != ReleaseNumbering.absolute,
          );
    }
    return episodes.length == 1 &&
        episodes.single == item.episode &&
        (seasons.isEmpty
            ? !requireSeason
            : seasons.length == 1 && seasons.single == item.season);
  }

  bool contradicts(PlaybackItem item, {AnimeEpisodeMapping? mapping}) {
    if (mapping != null &&
        !mapping.appliesTo(item.series?.id, item.season, item.episode)) {
      return true;
    }
    if (episodes.isNotEmpty) return !matches(item, mapping: mapping);
    return seasons.isNotEmpty &&
        (seasons.length != 1 || seasons.single != item.season);
  }
}
