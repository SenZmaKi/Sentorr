import 'package:test/test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/file_choice.dart';
import 'package:sentorr/player/stream/subtitle_files.dart';
import 'package:sentorr/torrents/anime/episode_mapping.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:torrent_stream/torrent_stream.dart';

final item = PlaybackItem(
  title: ImdbTitle(id: 'tt13611850', title: 'The Door of Hope'),
  series: ImdbTitle(id: 'tt2560140', title: 'Attack on Titan'),
  season: 4,
  episode: 3,
);
AnimeEpisodeMapping mapping(ReleaseNumbering numbering) => AnimeEpisodeMapping(
  seriesId: 'tt2560140',
  season: 4,
  lastEpisode: 28,
  absoluteOffset: 59,
  numbering: numbering,
);
TorrentStreamFile file(int id, String path, {int length = 100}) =>
    TorrentStreamFile(index: id, path: path, length: length, isPadFile: false);

void main() {
  test('absolute batch selects 62, excludes bare 03, and scopes subtitles to the same episode', () {
    final m = mapping(ReleaseNumbering.absolute);
    final wanted = file(1, 'Shingeki no Kyojin - 62.mkv');
    final files = [
      file(0, 'Shingeki no Kyojin - 03.mkv', length: 9999),
      wanted,
      file(2, 'Shingeki no Kyojin - 63.mkv'),
      file(3, 'Shingeki no Kyojin - 62.en.srt'),
      file(4, 'Shingeki no Kyojin - 03.en.srt'),
    ];
    expect(playableFile(files, item, pack: true, episodeMapping: m), wanted);
    expect(
      playableFile(
        [file(6, 'Season 4/62.mkv')],
        item,
        pack: true,
        episodeMapping: m,
      ),
      isNotNull,
    );
    expect(
      playableFile(
        [file(7, 'Season 3/62.mkv')],
        item,
        pack: true,
        episodeMapping: m,
      ),
      isNull,
    );
    expect(
      playableFile([files.first], item, pack: false, episodeMapping: m),
      isNull,
    );
    expect(
      subtitleFiles(files, wanted, item, episodeMapping: m).map((f) => f.index),
      [3],
    );
    expect(
      playableFile(
        [file(5, 'Shingeki no Kyojin - 62-63.mkv')],
        item,
        pack: true,
        episodeMapping: m,
      ),
      isNull,
    );
  });

  test('season-relative files stay relative even when the same IMDb episode has an absolute mapping', () {
    final m = mapping(ReleaseNumbering.season);
    final wanted = file(1, 'Shingeki no Kyojin The Final Season - 03.mkv');
    expect(
      playableFile(
        [wanted, file(2, 'Shingeki no Kyojin - 62.mkv', length: 9999)],
        item,
        pack: true,
        episodeMapping: m,
      ),
      wanted,
    );
    expect(
      playableFile(
        [file(3, 'Season 4/03.mkv')],
        item,
        pack: true,
        episodeMapping: m,
      ),
      isNotNull,
    );
  });

  test('explicit season labels and dual labels must agree, and mappings cannot cross season or series', () {
    final m = mapping(ReleaseNumbering.absolute);
    expect(
      playableFile(
        [file(1, 'Shingeki no Kyojin S04E03(E62).mkv')],
        item,
        pack: false,
        episodeMapping: m,
      ),
      isNotNull,
    );
    for (final name in [
      'Shingeki no Kyojin S01E03.mkv',
      'Shingeki no Kyojin S04E03(E63).mkv',
      'Shingeki no Kyojin S04E03-E62.mkv',
    ]) {
      expect(
        playableFile([file(1, name)], item, pack: false, episodeMapping: m),
        isNull,
      );
    }
    final other = PlaybackItem(
      title: item.title,
      series: item.series,
      season: 3,
      episode: 3,
    );
    final video = file(1, 'Shingeki no Kyojin - 62.mkv');
    expect(
      playableFile([video], other, pack: false, episodeMapping: m),
      isNull,
    );
    expect(
      subtitleFiles(
        [video, file(2, 'Shingeki no Kyojin - 62.en.srt')],
        video,
        other,
        episodeMapping: m,
      ),
      isEmpty,
    );
  });

  test('saved and paired release JSON preserves mapping; malformed mapping fails closed', () {
    final release = TorrentRelease(
      source: TorrentSourceId.nyaa,
      name: 'Shingeki - 60-87',
      infoHash: '0123456789abcdef0123456789abcdef01234567',
      magnet: Uri.parse(
        'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567',
      ),
      seeders: 5,
      sizeBytes: 1000,
      isSeasonPack: true,
      episodeMapping: mapping(ReleaseNumbering.absolute),
    );
    final json = releaseToJson(release);
    final restored = releaseFromJson(json)!;
    expect(restored.episodeMapping!.toJson(), release.episodeMapping!.toJson());
    expect(restored.episodeMapping!.releaseEpisode(3), 62);
    expect(
      releaseFromJson({
        ...json,
        'episodeMapping': {'season': '4'},
      }),
      isNull,
    );
    expect(
      releaseFromJson({...json}..remove('episodeMapping'))!.episodeMapping,
      isNull,
    );
  });
}
