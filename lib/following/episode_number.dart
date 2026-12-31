/// An episode's place in its series.
typedef EpisodeNumber = ({int season, int episode});

/// Orders episodes by season, then by number.
int compareEpisodes(EpisodeNumber a, EpisodeNumber b) =>
    a.season != b.season ? a.season - b.season : a.episode - b.episode;

EpisodeNumber? episodeNumberFromJson(Object? json) => switch (json) {
  {'season': final int season, 'episode': final int episode} => (
    season: season,
    episode: episode,
  ),
  _ => null,
};
