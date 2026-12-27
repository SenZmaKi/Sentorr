import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/file_choice.dart';
import 'package:sentorr/player/stream/subtitle_files.dart';
import 'package:sentorr/player/torrent_lookup.dart';
import 'package:sentorr/torrents/anime/adapter.dart';
import 'package:sentorr/torrents/diagnostics.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/torrents/resolver.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/torrents/sources/nyaa.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/anime_imdb.dart';
import '../support/anime_query.dart';
import 'nyaa_test.dart' as fixture;

void main() {
  late Dio dio;
  late FakeAnimeImdb imdb;
  late AnimeTorrentAdapter adapter;
  setUp(() {
    dio = Dio();
    imdb = FakeAnimeImdb(dio);
    adapter = AnimeTorrentAdapter(imdb);
  });
  tearDown(() => dio.close(force: true));
  test(
    'resolver to video and sidecar selection keeps the four-digit episode',
    () async {
      final item = PlaybackItem(
        title: ImdbTitle(id: 'tt12345', title: 'Episode'),
        series: ImdbTitle(
          id: 'tt0388629',
          title: 'One Piece',
          genres: ['Animation'],
        ),
        season: 1,
        episode: 1122,
      );
      final requests = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options.uri.queryParameters['q']!);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: fixture.page(
                  '${fixture.row(name: "[Group] One Piece - 1121 [1080p]")}'
                  '${fixture.row(name: "[Group] One Piece - 1122 [1080p]")}',
                ),
              ),
            );
          },
        ),
      );
      final result = await TorrentResolver(
        TorrentRepository([NyaaSource(dio, animeAdapter: adapter)]),
      ).resolve(torrentQueryFor(item));
      expect(result.candidates, hasLength(1));
      expect(requests, containsAll(['One Piece S01E1122', 'One Piece 1122']));
      TorrentStreamFile file(int i, String name) => TorrentStreamFile(
        index: i,
        path: name,
        length: 100,
        isPadFile: false,
      );
      final video = file(1, '[Group] One Piece - 1122 [1080p].mkv');
      final files = [
        file(0, '[Group] One Piece - 1121 [1080p].mkv'),
        video,
        file(2, 'One Piece - 1121.en.srt'),
        file(3, 'One Piece - 1122.en.srt'),
      ];
      expect(playableFile(files, item, pack: false), video);
      expect(playableFile([files.first], item, pack: false), isNull);
      final bare = file(4, '1122 - Episode.mkv');
      expect(playableFile([bare], item, pack: true), bare);
      expect(
        playableFile([file(5, '11221 - Episode.mkv')], item, pack: true),
        isNull,
      );
      expect(subtitleFiles(files, video, item).map((f) => f.index), [3]);
    },
  );

  test('old episodes fall back to bounded batches and require an exact file', () async {
    imdb.episodeNumber = 137;
    final requests = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, h) {
          final text = o.uri.queryParameters['q']!;
          requests.add(text);
          h.resolve(
            Response(
              requestOptions: o,
              statusCode: 200,
              data: fixture.page(
                text == 'Naruto Shippuden'
                    ? '${fixture.row(name: "Naruto Shippuden 001-250 [1080p]")}'
                          '${fixture.row(name: "Naruto Shippuden 251-500 [1080p]")}'
                          '${fixture.row(name: "Naruto Shippuden 251-500 + Movies [1080p]")}'
                    : '',
              ),
            ),
          );
        },
      ),
    );
    final result =
        await TorrentResolver(
          TorrentRepository([NyaaSource(dio, animeAdapter: adapter)]),
        ).resolve(
          animeQuery(id: 'tt0988824', title: 'Naruto Shippuden', episode: 137),
          preferences: TorrentPreferences(allowSeasonPackFallback: true),
        );
    expect(
      requests,
      containsAll([
        'Naruto Shippuden 137',
        'Naruto Shippuuden 137',
        'Naruto Shippuden S01E137',
        'Naruto Shippuden',
      ]),
    );
    final candidate = result.candidates.single;
    expect(candidate.release.isSeasonPack, isTrue);
    expect(candidate.requiresFileSelection, isTrue);
    final disabled =
        await TorrentResolver(
          TorrentRepository([NyaaSource(dio, animeAdapter: adapter)]),
        ).resolve(
          animeQuery(id: 'tt0988824', title: 'Naruto Shippuden', episode: 137),
          preferences: TorrentPreferences(allowAlternateSearchFallback: false),
        );
    expect(disabled.candidates, isEmpty);
    expect(disabled.attempts.single.preferenceRejections, {
      TorrentRejection.batchDisabled: 1,
    });
    final item = PlaybackItem(
      title: ImdbTitle(id: 'tt12345', title: 'Episode'),
      series: ImdbTitle(id: 'tt0988824', title: 'Naruto Shippuden'),
      season: 1,
      episode: 137,
    );
    TorrentStreamFile file(int index, String name) => TorrentStreamFile(
      index: index,
      path: name,
      length: 1000,
      isPadFile: false,
    );
    final wanted = file(1, 'Naruto Shippuden/Naruto Shippuden - 137.mkv');
    final other = file(2, 'Naruto Shippuden/Naruto Shippuden - 138.mkv');
    final combined = file(3, 'Naruto Shippuden/Naruto Shippuden - 137-138.mkv');
    expect(
      playableFile(
        [wanted, other, combined],
        item,
        pack: candidate.requiresFileSelection,
      ),
      wanted,
    );
    expect(
      playableFile(
        [other, combined],
        item,
        pack: candidate.requiresFileSelection,
      ),
      isNull,
    );
  });

  test(
    'empty alias search tries alternate spelling then original scene search',
    () async {
      imdb.episodeNumber = 3;
      final requests = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            final text = o.uri.queryParameters['q']!;
            requests.add(text);
            h.resolve(
              Response(
                requestOptions: o,
                statusCode: 200,
                data: fixture.page(
                  text.contains('S01E03')
                      ? fixture.row(
                          name: '[Group] Naruto Shippuden S01E03 [1080p]',
                        )
                      : '',
                ),
              ),
            );
          },
        ),
      );
      final releases = await NyaaSource(dio, animeAdapter: adapter).search(
        animeQuery(id: 'tt0988824', title: 'Naruto Shippuden', episode: 3),
      );
      expect(releases, hasLength(1));
      expect(
        requests,
        containsAll([
          'Naruto Shippuden 03',
          'Naruto Shippuuden 03',
          'Naruto Shippuden S01E03',
        ]),
      );
    },
  );
}
