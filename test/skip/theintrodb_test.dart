import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/theintrodb.dart';
import 'package:sentorr/tmdb/client.dart';

import '../support/json_adapter.dart';

void main() {
  const episode = (tv: true, id: 85937, season: 4, episode: 5);
  const movie = (tv: false, id: 27205, season: null, episode: null);

  TheIntroDbClient client(
    JsonAdapter api,
    TmdbRef? ref, [
    List<String>? asked,
  ]) => TheIntroDbClient(api.dio, (id, {cancelToken}) async {
    asked?.add(id);
    return ref;
  });

  test('an episode is asked for in TMDB\'s numbering', () async {
    final api = JsonAdapter(
      (_) => (
        200,
        {
          'tvdb_id': 348545,
          'group_duration_ms': 1437000,
          'intro': [
            {'start_ms': null, 'end_ms': 246511},
            {'start_ms': 300000, 'end_ms': 330000},
          ],
          'recap': [
            {'start_ms': 9000, 'end_ms': 5000},
          ],
          'credits': [
            {'start_ms': 1345000, 'end_ms': null},
          ],
          'preview': [
            {'start_ms': 1400000, 'end_ms': null},
          ],
        },
      ),
    );
    final asked = <String>[];

    // Demon Slayer: IMDb's S3E5 is TMDB's S4E5.
    final found = await client(
      api,
      episode,
      asked,
    ).segments('tt27643967', episode: true);

    expect(asked, ['tt27643967']);
    expect(api.requests.single.uri.queryParameters, {
      'tmdb_id': '85937',
      'season': '4',
      'episode': '5',
      'details': 'true',
    });
    // The first intro, from the start; the backwards recap is dropped and
    // the credits run to the end. Previews are not skipped.
    expect(found.byKind.keys, {SegmentKind.intro, SegmentKind.credits});
    expect(found[SegmentKind.intro]!.start, Duration.zero);
    expect(found[SegmentKind.intro]!.end, const Duration(milliseconds: 246511));
    expect(found[SegmentKind.credits]!.end, isNull);
    expect(found[SegmentKind.credits]!.source, SkipSource.theIntroDb);
  });

  test('a movie sends no season and nothing found is no segments', () async {
    final api = JsonAdapter((_) => (404, {'code': 'no_submissions'}));
    expect(
      (await client(api, movie).segments('tt1375666', episode: false)).isEmpty,
      isTrue,
    );
    expect(api.requests.single.uri.queryParameters, {
      'tmdb_id': '27205',
      'details': 'true',
    });
  });

  test('credits in the first half are opening credits, not the end', () async {
    // One Piece S4E106 on TheIntroDB.
    final api = JsonAdapter(
      (_) => (
        200,
        {
          'group_duration_ms': 1416000,
          'intro': [
            {'start_ms': null, 'end_ms': 131000},
          ],
          'credits': [
            {'start_ms': 0, 'end_ms': 185561},
          ],
        },
      ),
    );
    final found = await client(
      api,
      episode,
    ).segments('tt0987447', episode: true);
    expect(found.byKind.keys, {SegmentKind.intro});
  });

  test(
    'credits that resume after a scene are kept, overlaps are not',
    () async {
      final api = JsonAdapter(
        (_) => (
          200,
          {
            'group_duration_ms': 1000000,
            'credits': [
              {'start_ms': 0, 'end_ms': 60000},
              {'start_ms': 800000, 'end_ms': 850000},
              {'start_ms': 900000, 'end_ms': null},
              {'start_ms': 805000, 'end_ms': 852000},
            ],
          },
        ),
      );
      final found = await client(api, movie).segments('tt1', episode: false);
      expect(found[SegmentKind.credits]!.start, const Duration(seconds: 800));
      expect(found.later.single.start, const Duration(seconds: 900));
      expect(found.later.single.end, isNull);
    },
  );

  test('an episode TMDB cannot place is never guessed at', () async {
    final api = JsonAdapter((_) => (200, {}));
    for (final ref in [
      null,
      movie,
      (tv: true, id: 1, season: null, episode: null),
    ]) {
      expect(
        (await client(api, ref).segments('tt1', episode: true)).isEmpty,
        isTrue,
      );
    }
    expect(
      (await client(api, episode).segments('tt1', episode: false)).isEmpty,
      isTrue,
    );
    expect(api.requests, isEmpty);
  });

  test('an outage leaves the item without its timestamps', () async {
    final api = JsonAdapter((_) => (500, {}));
    expect(
      (await client(api, episode).segments('tt1', episode: true)).isEmpty,
      isTrue,
    );
  });

  test('cancellation is passed on', () async {
    await expectLater(
      client(
        JsonAdapter((_) => (200, {})),
        episode,
      ).segments('tt1', episode: true, cancelToken: CancelToken()..cancel()),
      throwsA(isA<DioException>()),
    );
  });
}
