import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:sentorr/torrents/anime/adapter.dart';
import 'package:sentorr/torrents/anime/numbering.dart';
import 'package:sentorr/torrents/anime/episode_mapping.dart';
import 'package:sentorr/torrents/models.dart';

import '../support/anime_imdb.dart';

TorrentQuery intent(String id, String title, int season, int episode) =>
    TorrentQuery(
      title: title,
      imdbId: id,
      episodeImdbId: 'tt12345',
      season: season,
      episode: episode,
      genres: {'Animation'},
    );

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

  test('one-season seasonal anime uses direct equivalence without classifying it as ongoing', () async {
    imdb.episodeNumber = 3;
    final q = (await adapter.adapt(intent('tt0877057', 'Death Note', 1, 3)))!;
    expect(q.profile.numbering, isA<DirectNumbering>());
    expect(q.searchTexts, containsAll(['Death Note S01E03', 'Death Note 03']));
    expect(q.rejection('[Group] Death Note - 03 [1080p]'), isNull);
    expect(q.rejection('[Group] Death Note S01E03 [1080p]'), isNull);
    imdb.seasons = [1, 2];
    final changed = (await adapter.adapt(
      intent('tt0877057', 'Death Note', 1, 3),
    ))!;
    expect(changed.targets, isEmpty);
    expect(changed.rejection('[Group] Death Note - 03 [1080p]'), isNotNull);
    expect(changed.rejection('[Group] Death Note S01E03 [1080p]'), isNull);
  });

  test('AoT maps S04E03 to 62, while installment aliases also permit local episode 03', () async {
    imdb.seasons = [1, 2, 3, 4];
    imdb.seasonNumber = 4;
    imdb.episodeNumber = 3;
    imdb.pageSize = 7;
    imdb.catalog.addAll({
      1: animeSeason(1, 25),
      2: animeSeason(2, 12),
      3: animeSeason(3, 22),
    });
    final q = (await adapter.adapt(
      intent('tt2560140', 'Attack on Titan', 4, 3),
    ))!;
    expect(q.numbering!.offset, 59);
    expect(imdb.episodePages.length, greaterThan(3));
    for (final name in [
      '[Judas] Shingeki no Kyojin S04E03 [1080p]',
      '[EMBER] Shingeki no Kyojin S04E03(E62) [1080p]',
      '[SubsPlease] Shingeki no Kyojin (The Final Season) - 62 [1080p]',
      '[Erai-raws] Shingeki no Kyojin - The Final Season - 03 [1080p]',
    ]) {
      expect(q.rejection(name), isNull, reason: name);
    }
    final absolute = q.check('[SubsPlease] Shingeki no Kyojin - 62 [1080p]');
    expect(absolute.mapping!.numbering, ReleaseNumbering.absolute);
    expect(
      q
          .check(
            '[Erai-raws] Shingeki no Kyojin - The Final Season - 03 [1080p]',
          )
          .mapping!
          .numbering,
      ReleaseNumbering.season,
    );
    for (final name in [
      '[Group] Shingeki no Kyojin - 03 [1080p]',
      '[Group] Shingeki no Kyojin S01E03 [1080p]',
      '[Group] Shingeki no Kyojin S04E03(E63) [1080p]',
      '[Group] Shingeki no Kyojin S04E03-E62 [1080p]',
      '[Group] Shingeki no Kyojin - 63 [1080p]',
    ]) {
      expect(q.rejection(name), isNotNull, reason: name);
    }
  });

  test(
    'MHA counts positive numbered episodes, not the extra episode-zero record',
    () async {
      imdb.seasons = [1, 2, 3, 4];
      imdb.seasonNumber = 4;
      imdb.episodeNumber = 3;
      imdb.catalog.addAll({
        1: animeSeason(1, 13),
        2: animeSeason(2, 25, episodeZero: true),
        3: animeSeason(3, 25),
      });
      final q = (await adapter.adapt(
        intent('tt5626028', 'My Hero Academia', 4, 3),
      ))!;
      expect(q.numbering!.offset, 63);
      expect(
        q.rejection('[HorribleSubs] Boku no Hero Academia - 66 [1080p]'),
        isNull,
      );
      expect(
        q.rejection('[Group] Boku no Hero Academia 4th Season - 03 [1080p]'),
        isNull,
      );
      expect(
        q.rejection('[Group] Boku no Hero Academia - 67 [1080p]'),
        isNotNull,
      );
      imdb.episodeNumber = 0;
      expect(
        await adapter.adapt(intent('tt5626028', 'My Hero Academia', 2, 0)),
        isNull,
      );
    },
  );

  test('missing or duplicate earlier episodes disable mapping but retain scene aliases', () async {
    imdb.seasons = [1, 2];
    imdb.seasonNumber = 2;
    imdb.episodeNumber = 1;
    imdb.catalog[1] = animeSeason(1, 24);
    final request = intent('tt2560140', 'Attack on Titan', 2, 1);
    final incomplete = (await adapter.adapt(request))!;
    expect(incomplete.numbering, isNull);
    expect(
      incomplete.rejection('[Group] Shingeki no Kyojin S02E01 [1080p]'),
      isNull,
    );
    expect(
      incomplete.rejection('[Group] Shingeki no Kyojin - 26 [1080p]'),
      isNotNull,
    );
    imdb.catalog[1] = [...animeSeason(1, 25), animeSeason(1, 25).first];
    expect((await adapter.adapt(request))!.numbering, isNull);
  });

  test(
    'AoT finale cuts and unreviewed MHA seasons keep scene numbering only',
    () async {
      for (final request in [
        intent('tt2560140', 'Attack on Titan', 4, 29),
        intent('tt5626028', 'My Hero Academia', 5, 1),
      ]) {
        imdb.seasons = [1, 2, 3, 4, 5];
        imdb.seasonNumber = request.season!;
        imdb.episodeNumber = request.episode!;
        final q = (await adapter.adapt(request))!;
        expect(q.targets, isEmpty);
        expect(q.rejection('${request.searchText} [1080p]'), isNull);
      }
    },
  );
}
