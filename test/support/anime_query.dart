import 'package:sentorr/torrents/models.dart';

TorrentQuery animeQuery({
  String id = 'tt0388629',
  String title = 'One Piece',
  int season = 1,
  int? episode = 1122,
  Set<String> languages = const {},
}) => TorrentQuery(
  title: title,
  imdbId: id,
  episodeImdbId: episode == null ? null : 'tt12345',
  season: season,
  episode: episode,
  genres: {'Animation'},
  languages: languages,
);
