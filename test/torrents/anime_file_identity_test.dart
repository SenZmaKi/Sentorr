import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/file_choice.dart';
import 'package:sentorr/player/stream/subtitle_files.dart';
import 'package:test/test.dart';
import 'package:torrent_stream/torrent_stream.dart';

void main() {
  test(
    'mixed anime bundles exclude numbered movies, specials and their sidecars',
    () {
      final item = PlaybackItem(
        title: ImdbTitle(id: 'tt0841699', title: 'Episode'),
        series: ImdbTitle(id: 'tt0409591', title: 'Naruto'),
        season: 1,
        episode: 1,
      );
      var index = 0;
      TorrentStreamFile file(String path, int length) => TorrentStreamFile(
        index: index++,
        path: 'Naruto Complete (001-220 + Movies)/$path',
        length: length,
        isPadFile: false,
      );
      final video = file('Naruto - 001.mkv', 100);
      final subtitle = file('Naruto - 001.en.srt', 10);
      final files = [
        file('Movies/01.mkv', 1000),
        file('Naruto Movie 01.mkv', 1000),
        file('Specials/Naruto - 001.mkv', 1000),
        file('Movies/Naruto - 001.en.srt', 10),
        file('Naruto Movie 01.en.srt', 10),
        file('Naruto - 002.mkv', 1000),
        video,
        subtitle,
      ];
      expect(playableFile(files, item, pack: true), video);
      expect(subtitleFiles(files, video, item), [subtitle]);
      expect(
        playableFile(files.where((f) => f != video).toList(), item, pack: true),
        isNull,
      );
    },
  );
}
