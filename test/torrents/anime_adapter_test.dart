import 'package:dio/dio.dart';
import 'package:test/test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/torrents/anime/adapter.dart';
import 'package:sentorr/torrents/diagnostics.dart';

import '../support/anime_imdb.dart';
import '../support/anime_query.dart';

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
    'verified continuous run maps syntax; IMDb identity stays unchanged',
    () async {
      final original = animeQuery();
      final mapped = (await adapter.adapt(original))!;
      expect(
        mapped.searchTexts,
        containsAll(['One Piece S01E1122', 'One Piece 1122']),
      );
      expect(mapped.original, same(original));
      expect(original.searchText, 'One Piece S01E1122');
      for (final name in [
        '[SubsPlease] One Piece - 1122 (1080p) [ABCDEF12].mkv',
        '[Group] One Piece - 1122v2 [1080p]',
        '[Group] One Piece S01E1122 [1080p]',
      ]) {
        expect(mapped.rejection(name), isNull, reason: name);
      }
    },
  );

  test(
    'no guessing for unknown IDs, other seasons, specials, packs or overrides',
    () async {
      for (final intent in [
        animeQuery(id: 'tt999'),
        animeQuery(season: 2),
        animeQuery(episode: 0),
        animeQuery(episode: null),
        animeQuery(title: 'Another Show'),
      ]) {
        expect(await adapter.adapt(intent), isNull);
      }
      imdb.seasons = [1, 2];
      expect((await adapter.adapt(animeQuery()))!.targets, isEmpty);
      imdb.seasons = [0, 1];
      expect(await adapter.adapt(animeQuery()), isNotNull);
      imdb.episodeNumber = 1121;
      expect(await adapter.adapt(animeQuery()), isNull);
      imdb.error = const ImdbException('Offline');
      expect(await adapter.adapt(animeQuery()), isNull);
      final token = CancelToken()..cancel('Superseded');
      await expectLater(
        adapter.adapt(animeQuery(), cancelToken: token),
        throwsA(isA<DioException>()),
      );
    },
  );

  test(
    'aliases stay inside their own series and matching rejects ambiguity',
    () async {
      imdb.episodeNumber = 137;
      final mapped = (await adapter.adapt(
        animeQuery(id: 'tt0988824', title: 'Naruto: Shippuden', episode: 137),
      ))!;
      expect(
        mapped.searchTexts,
        containsAll(['Naruto Shippuden 137', 'Naruto Shippuuden 137']),
      );
      expect(
        mapped.rejection('[Group] Naruto Shippuuden - 137 [1080p]'),
        isNull,
      );
      for (final name in [
        '[Group] Naruto - 137 [1080p]',
        '[Group] Boruto - 137 [1080p]',
        '[Group] Naruto Shippuden - 136 [1080p]',
        '[Group] Naruto Shippuden - 137+138 [1080p]',
        '[Group] Naruto Shippuden - 138-250 [1080p]',
        '[Group] Naruto Shippuden OVA - 137 [1080p]',
        '[Group] Naruto Shippuden S02E137 [1080p]',
        '[Group] Naruto Shippuden Complete [1080p]',
      ]) {
        expect(mapped.rejection(name), isNotNull, reason: name);
      }
    },
  );

  test(
    'translated category and subtitle language do not imply English audio',
    () async {
      final mapped = (await adapter.adapt(animeQuery(languages: {'English'})))!;
      expect(
        mapped.rejection('[Group] One Piece - 1122 [English Dub] [1080p]'),
        isNull,
      );
      for (final tags in ['[English Sub]', '[1080p]', '[Japanese]']) {
        expect(
          mapped.rejection('[Group] One Piece - 1122 $tags'),
          TorrentRejection.languageUnconfirmed,
        );
      }
    },
  );
}
