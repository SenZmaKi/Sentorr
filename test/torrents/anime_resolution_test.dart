import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/file_choice.dart';
import 'package:sentorr/player/stream/subtitle_files.dart';
import 'package:sentorr/torrents/anime/adapter.dart';
import 'package:sentorr/torrents/anime/episode_mapping.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/torrents/resolver.dart';
import 'package:sentorr/torrents/sources/nyaa.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/anime_imdb.dart';
import 'nyaa_test.dart' as fixture;

void main() {
  late Dio dio;
  late FakeAnimeImdb imdb;
  late NyaaSource source;
  late TorrentQuery query;
  setUp(() {
    dio = Dio();
    imdb = FakeAnimeImdb(dio)
      ..seasons = [1, 2, 3, 4]
      ..seasonNumber = 4
      ..episodeNumber = 3;
    imdb.catalog.addAll({
      1: animeSeason(1, 25),
      2: animeSeason(2, 12),
      3: animeSeason(3, 22),
    });
    source = NyaaSource(dio, animeAdapter: AnimeTorrentAdapter(imdb));
    query = TorrentQuery(
      title: 'Attack on Titan',
      imdbId: 'tt2560140',
      episodeImdbId: 'tt13611850',
      season: 4,
      episode: 3,
      genres: {'Animation'},
    );
  });
  tearDown(() => dio.close(force: true));

  String row(String name, int id) => fixture
      .row(name: name)
      .replaceAll(fixture.hash, id.toRadixString(16).padLeft(40, '0'));

  test('normal and mapped discoveries merge, persist, and select the matching video and sidecar', () async {
    final searched = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          final text = o.uri.queryParameters['q']!;
          searched.add(text);
          final name = switch (text) {
            'Attack on Titan S04E03' => row(
              '[Group] Attack on Titan S04E03 [1080p]',
              1,
            ),
            'Attack on Titan 62' => row(
              '[Group] Shingeki no Kyojin - 62 [1080p]',
              2,
            ),
            'Shingeki no Kyojin The Final Season 03' => row(
              '[Group] Shingeki no Kyojin The Final Season - 03 [1080p]',
              3,
            ),
            _ => '',
          };
          h.resolve(
            Response(
              requestOptions: o,
              statusCode: 200,
              data: fixture.page(name),
            ),
          );
        },
      ),
    );
    final result = await TorrentResolver(TorrentRepository([source]))
        .resolve(query);
    expect(result.candidates, hasLength(3));
    expect(
      searched,
      containsAll(['Attack on Titan S04E03', 'Attack on Titan 62']),
    );
    final absolute = result.candidates
        .map((c) => c.release)
        .singleWhere(
          (r) => r.episodeMapping!.numbering == ReleaseNumbering.absolute,
        );
    final saved = releaseFromJson(releaseToJson(absolute))!;
    final item = PlaybackItem(
      title: ImdbTitle(id: query.episodeImdbId!, title: 'The Door of Hope'),
      series: ImdbTitle(id: query.imdbId!, title: query.title),
      season: 4,
      episode: 3,
    );
    TorrentStreamFile file(int id, String path) =>
        TorrentStreamFile(index: id, path: path, length: 100, isPadFile: false);
    final video = file(0, 'Shingeki no Kyojin - 62.mkv');
    final caption = file(1, 'Shingeki no Kyojin - 62.en.srt');
    final files = [
      video,
      caption,
      file(2, 'Shingeki no Kyojin - 03.mkv'),
      file(3, 'Shingeki no Kyojin - 03.en.srt'),
    ];
    expect(
      playableFile(
        files,
        item,
        pack: saved.isPack,
        episodeMapping: saved.episodeMapping,
      ),
      video,
    );
    expect(
      subtitleFiles(files, video, item, episodeMapping: saved.episodeMapping),
      [caption],
    );
  });

  test('a failed alternate query preserves successful season results; total failure remains a source failure', () async {
    var allFail = false;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          if (!allFail &&
              o.uri.queryParameters['q'] == 'Attack on Titan S04E03') {
            h.resolve(
              Response(
                requestOptions: o,
                statusCode: 200,
                data: fixture.page(
                  row('[Group] Attack on Titan S04E03 [1080p]', 1),
                ),
              ),
            );
          } else {
            h.reject(
              DioException(
                requestOptions: o,
                type: DioExceptionType.connectionError,
              ),
            );
          }
        },
      ),
    );
    final repository = TorrentRepository([source]);
    final partial = await repository.search(query);
    expect(partial.releases, hasLength(1));
    allFail = true;
    final failed = await repository.search(query);
    expect(failed.releases, isEmpty);
    expect(failed.failures, hasLength(1));
  });
}
