/// How an accepted release numbers files without an explicit season marker.
enum ReleaseNumbering { season, absolute }

/// A verified equivalence for one IMDb season. Kept on releases so resumed,
/// downloaded and paired playback use the same interpretation as discovery.
class AnimeEpisodeMapping {
  AnimeEpisodeMapping({
    required this.seriesId,
    required this.season,
    required this.lastEpisode,
    required this.absoluteOffset,
    required this.numbering,
  }) {
    if (!RegExp(r'^tt\d+$').hasMatch(seriesId) ||
        season < 1 ||
        lastEpisode < 1 ||
        absoluteOffset < 0 ||
        lastEpisode + absoluteOffset > 9999) {
      throw ArgumentError('Invalid anime episode mapping');
    }
  }

  final String seriesId;
  final int season, lastEpisode, absoluteOffset;
  final ReleaseNumbering numbering;

  bool appliesTo(String? id, int? s, int? episode) =>
      id == seriesId &&
      s == season &&
      episode != null &&
      episode >= 1 &&
      episode <= lastEpisode;

  int releaseEpisode(int episode) =>
      episode + (numbering == ReleaseNumbering.absolute ? absoluteOffset : 0);

  bool matchesNumbers(
    List<int> seasons,
    List<int> episodes,
    int episode, {
    required String label,
    bool requireSeason = false,
    bool seasonFromFolder = false,
  }) {
    if (episodes.length != 1 || seasons.length > 1) return false;
    // Anitomy ignores the parenthesized absolute tag in S04E03(E62).
    // Validate it explicitly, rather than trusting contradictory labels.
    final tag = RegExp(
      r'\bs\d{1,2}e\d{1,4}\s*\(e?(\d{1,4})\)',
      caseSensitive: false,
    ).firstMatch(label);
    if (tag != null && int.parse(tag[1]!) != episode + absoluteOffset) {
      return false;
    }
    if (seasons.isNotEmpty) {
      return seasons.single == season &&
          episodes.single ==
              (seasonFromFolder ? releaseEpisode(episode) : episode);
    }
    return !requireSeason && episodes.single == releaseEpisode(episode);
  }

  Map<String, Object> toJson() => {
    'seriesId': seriesId,
    'season': season,
    'lastEpisode': lastEpisode,
    'absoluteOffset': absoluteOffset,
    'numbering': numbering.name,
  };

  static AnimeEpisodeMapping? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['seriesId'], season = value['season'];
    final last = value['lastEpisode'], offset = value['absoluteOffset'];
    final numbering = ReleaseNumbering.values
        .where((n) => n.name == value['numbering'])
        .firstOrNull;
    if (id is! String ||
        season is! int ||
        last is! int ||
        offset is! int ||
        numbering == null) {
      return null;
    }
    try {
      return AnimeEpisodeMapping(
        seriesId: id,
        season: season,
        lastEpisode: last,
        absoluteOffset: offset,
        numbering: numbering,
      );
    } on ArgumentError {
      return null;
    }
  }
}
