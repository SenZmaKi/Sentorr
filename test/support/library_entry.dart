import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/library/models.dart';

import 'fake_torrents.dart';

PlaybackItem episode({int season = 1, int number = 3}) => PlaybackItem(
  title: ImdbTitle(id: 'tt90', title: 'The Pilot'),
  series: ImdbTitle(id: 'tt9', title: 'Show: Reborn?', releaseYear: 2019),
  season: season,
  episode: number,
);

LibraryEntry entry(PlaybackItem item) => LibraryEntry(
  item: item,
  downloadId: 'd1',
  release: fakeRelease(1, name: 'Show S01E03 1080p', pack: true),
  fileIndex: 2,
  path: '/downloads/Show Reborn (2019)/Season 01/Show Reborn S01E03.mkv',
  addedAt: DateTime(2026, 10, 2),
  origin: LibraryOrigin.series,
);
