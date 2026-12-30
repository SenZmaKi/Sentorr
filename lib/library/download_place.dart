import '../player/models.dart';

/// What a link into Downloads points at. The page finds which tab holds it
/// when it opens, so a link made while something downloaded still lands
/// once it finished.
sealed class DownloadPlace {
  const DownloadPlace();

  bool covers(PlaybackItem item);
}

class DownloadedItem extends DownloadPlace {
  const DownloadedItem(this.id);

  /// The movie's or episode's IMDb id.
  final String id;

  @override
  bool covers(PlaybackItem item) => item.id == id;
}

class DownloadedSeason extends DownloadPlace {
  const DownloadedSeason(this.seriesId, this.season);

  final String seriesId;
  final int season;

  @override
  bool covers(PlaybackItem item) =>
      item.series?.id == seriesId && item.season == season;
}

class DownloadedCollection extends DownloadPlace {
  const DownloadedCollection(this.movies);

  /// IMDb ids of the collection's movies.
  final Set<String> movies;

  @override
  bool covers(PlaybackItem item) => !item.isEpisode && movies.contains(item.id);
}
