import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:sentorr/shared/net/interceptors/request_logging.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/imdb/queries.dart';
import 'package:sentorr/imdb/repository.dart';
import 'package:test/test.dart';

Map<String, dynamic> evidence(String stem) => jsonDecode(
  File('test/imdb/fixtures/$stem.response.json').readAsStringSync(),
) as Map<String, dynamic>;

void main() {
  late Dio dio;
  late ImdbRepository repository;
  late Object payload;
  late RequestOptions request;
  var calls = 0;
  setUp(() {
    calls = 0;
    payload = {};
    dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) {
            calls++;
            request = o;
            h.resolve(
              Response(requestOptions: o, statusCode: 200, data: payload),
            );
          },
        ),
      );
    repository = ImdbRepository(dio);
  });
  tearDown(() => dio.close());

  test(
    'titles come back in the order asked, unwatchable ones left out',
    () async {
      Map<String, Object?> title(String id, String type) => {
        'id': id,
        'titleText': {'text': id},
        'titleType': {'id': type, 'text': type, 'canHaveEpisodes': false},
      };
      payload = {
        'data': {
          'titles': [
            title('tt2', 'movie'),
            title('tt3', 'videoGame'),
            null,
            title('tt1', 'movie'),
          ],
        },
      };
      final titles = await repository.getTitles(['tt1', 'tt2', 'tt3', 'tt4']);
      expect([for (final t in titles) t.id], ['tt1', 'tt2']);
      expect((request.data as Map)['variables'], {
        'ids': ['tt1', 'tt2', 'tt3', 'tt4'],
      });
      expect(await repository.getTitles(const []), isEmpty);
      expect(calls, 1);
    },
  );

  test('combined movie detail decodes sparse episode metadata and polymorphic credits', () async {
    payload = evidence('title-combined-movie');
    // Append a known image page to the earlier research projection.
    final title = ((payload as Map)['data'] as Map)['title'] as Map;
    title['images'] = {
      'edges': [
        {
          'node': {
            'url': 'portrait',
            'width': 2000,
            'height': 3000,
            'type': 'poster',
          },
        },
        {
          'node': {
            'url': 'landscape',
            'width': 1920,
            'height': 1080,
            'type': 'still_frame',
          },
        },
      ],
      'pageInfo': {'hasNextPage': false},
    };
    final details = await repository.getTitleDetails(
      'tt0133093',
      previewLimit: 2,
    );
    expect(details.title.title, 'The Matrix');
    expect(details.seasons, isEmpty);
    expect(details.episodeCount, isNull);
    expect(
      details.principalCredits.map((c) => c.kind),
      containsAll(['Crew', 'Cast']),
    );
    expect(details.backdropCandidate?.url, 'landscape');
    expect(calls, 1);
    expect(request.method, 'POST');
    expect((request.data as Map).containsKey('extensions'), isFalse);
  });

  test('series details preserve numeric seasons and total episodes', () async {
    payload = evidence('title-combined-series');
    final title = ((payload as Map)['data'] as Map)['title'] as Map;
    title['images'] = {
      'edges': [],
      'pageInfo': {'hasNextPage': false},
    };
    final details = await repository.getTitleDetails('tt0903747');
    expect(details.title.canHaveEpisodes, isTrue);
    expect(details.seasons, [1, 2, 3, 4, 5]);
    expect(details.episodeCount, 62);
    expect(details.videos, isNotEmpty);
  });

  test(
    'episode cursors pass through and season numbers remain numeric',
    () async {
      payload = evidence('title-episodes-page1');
      final first = await repository.getEpisodes('tt0903747', 2, limit: 2);
      expect(first.items.map((e) => e.episodeNumber), [1, 2]);
      expect(first.total, 13);
      payload = evidence('title-episodes-page2');
      final second = await repository.getEpisodes(
        'tt0903747',
        2,
        limit: 2,
        cursor: first.nextCursor,
      );
      expect(second.items.map((e) => e.episodeNumber), [3, 4]);
      expect((request.data as Map)['variables']['after'], first.nextCursor);
      expect((request.data as Map)['variables']['season'], '2');
    },
  );

  test('reviews preserve spoiler information and second page IDs', () async {
    payload = evidence('title-reviews-page1');
    final first = await repository.getReviews('tt0133093', limit: 2);
    expect(first.items.every((r) => r.spoiler == false), isTrue);
    expect(first.items.first.content, isNotEmpty);
    payload = evidence('title-reviews-page2');
    final second = await repository.getReviews(
      'tt0133093',
      limit: 2,
      cursor: first.nextCursor,
    );
    expect(second.items.first.id, isNot(first.items.first.id));
    expect((request.data as Map)['variables']['filter'], {
      'spoiler': 'EXCLUDE',
    });
  });

  test('search maps node.title and preserves sparse optional fields', () async {
    payload = {
      'data': {
        'advancedTitleSearch': {
          'total': 1,
          'pageInfo': {'hasNextPage': false, 'endCursor': 'ignored'},
          'edges': [
            {
              'node': {
                'title': {
                  'id': 'tt0133093',
                  'titleText': {'text': 'The Matrix'},
                  'titleType': {'id': 'movie'},
                },
              },
            },
          ],
        },
      },
    };
    final filters = ImdbSearchFilters(
      term: 'matrix',
      genres: ['Action'],
      rating: ImdbRange(min: 5.0, max: 10.0),
      runtimeMinutes: ImdbRange(min: 60, max: 240),
    );
    final results = await repository.searchTitles(filters);
    expect(results.items.single.rating, isNull);
    expect(results.nextCursor, isNull);
    final variables = (request.data as Map)['variables'] as Map;
    expect(variables['constraints']['genreConstraint'], {
      'allGenreIds': ['Action'],
    });
    expect(variables['sort'], {'sortBy': 'POPULARITY', 'sortOrder': 'ASC'});
  });

  test('structured GraphQL errors fail once even with partial data', () async {
    payload = {
      'data': {
        'topMeterTitles': {'edges': []},
      },
      'errors': [
        {
          'message': 'Denied',
          'path': ['topMeterTitles'],
          'extensions': {'code': 'FORBIDDEN'},
        },
      ],
    };
    await expectLater(
      repository.trendingTitles(),
      throwsA(
        isA<ImdbException>()
            .having((e) => e.codes, 'codes', ['FORBIDDEN'])
            .having((e) => e.paths, 'paths', [
              ['topMeterTitles'],
            ]),
      ),
    );
    expect(calls, 1);
  });

  test(
    'missing title, broken cursor, and malformed JSON fail explicitly',
    () async {
      payload = {
        'data': {'title': null},
      };
      await expectLater(
        repository.getTitleDetails('tt0000000'),
        throwsA(isA<ImdbException>()),
      );
      payload = {
        'data': {
          'advancedTitleSearch': {
            'edges': [],
            'pageInfo': {'hasNextPage': true},
          },
        },
      };
      await expectLater(
        repository.searchTitles(ImdbSearchFilters()),
        throwsA(isA<ImdbException>()),
      );
      payload = '<html>challenge</html>';
      await expectLater(
        repository.trendingTitles(),
        throwsA(isA<ImdbException>()),
      );
    },
  );

  test('input errors occur before any request', () async {
    await expectLater(repository.trendingTitles(limit: 0), throwsRangeError);
    await expectLater(
      repository.getTitleDetails('invalid'),
      throwsArgumentError,
    );
    await expectLater(
      repository.getEpisodes('tt0903747', -1),
      throwsRangeError,
    );
    expect(() => ImdbRange(min: 10, max: 1), throwsArgumentError);
    expect(calls, 0);
  });

  test('suggestions tell titles from people and drop franchises', () async {
    payload = {
      'd': [
        {'id': 'tt0133093', 'l': 'The Matrix', 'y': 1999, 'qid': 'movie'},
        {'id': 'nm0000206', 'l': 'Keanu Reeves', 's': 'Actor, Speed (1994)'},
        {'id': 'in0000304', 'l': 'Matrix franchise'},
      ],
    };
    expect((await repository.suggest(' ')).titles, isEmpty);
    final found = await repository.suggest(' Matrix & Friends ');
    expect(found.titles.map((t) => t.id), ['tt0133093']);
    expect(found.people.single.person.name, 'Keanu Reeves');
    expect(found.people.single.knownFor, 'Actor, Speed (1994)');
    expect(found.leadingPeople, 0);
    expect(request.extra[privatePathKey], isTrue);
    expect(request.path, endsWith('matrix%20%26%20friends.json'));
  });

  test('person details map profile facts and a dated filmography', () async {
    payload = evidence('person-details');
    final person = await repository.getPerson('nm0000138', photoLimit: 3);
    expect(person.name, 'Leonardo DiCaprio');
    expect(person.birthDate?.dateTime, DateTime(1974, 11, 11));
    expect(person.deathDate, isNull);
    expect(person.height, '6′ (1.83 m)');
    expect(person.professions, contains('Actor'));
    expect(person.prestigiousAward?.name, 'Oscar');
    expect(person.awardWins, 126);
    expect(person.knownFor, hasLength(3));
    expect(person.images, hasLength(3));
    // Newest first by start year, IMDb's order kept within a year.
    expect(person.credits.map((c) => '${c.title.title}/${c.categoryId}'), [
      'The Wolf of Wall Street/actor',
      'The Wolf of Wall Street/producer',
      'Inception/actor',
      'Titanic/actor',
      // Dated by their own episodes, not the 1985 premiere; IMDb's order
      // holds within 1991.
      'Growing Pains/actor',
      'Critters 3/actor',
      'Parenthood/actor',
    ]);
    final series = person.credits[4];
    expect(series.episodeCount, 23);
    expect(series.episodeYears, (1991, 1992));
    expect(series.year, 1991);
    expect(series.characters, ['Luke Brower']);
    expect(person.credits.first.episodeCount, isNull);
    expect(person.credits[1].jobs, isNotEmpty);
    final variables = (request.data as Map)['variables'] as Map;
    expect(variables['categories'], personCreditCategories);
  });

  test('a profile keeps the sections IMDb sent when one fails', () async {
    final full = evidence('person-details');
    final name = (full['data'] as Map)['name'] as Map;
    name['images'] = null;
    // A malformed credit costs itself, a malformed section only itself.
    final edges = (name['credits'] as Map)['edges'] as List;
    ((edges.first as Map)['node'] as Map)['title'] = {'id': 5};
    name['trivia'] = {'edges': 'nonsense'};
    payload = {
      ...full,
      'errors': [
        {
          'message': 'timeout',
          'path': ['name', 'images'],
        },
      ],
    };
    final person = await repository.getPerson('nm0000138');
    expect(person.name, 'Leonardo DiCaprio');
    expect(person.credits, hasLength(6));
    expect(person.missing, {PersonSection.photos, PersonSection.trivia});
  });

  test('later credits are asked for from the cursor', () async {
    payload = {
      'data': {
        'name': {
          'credits': {
            'total': 300,
            'pageInfo': {'hasNextPage': false},
            'edges': [],
          },
        },
      },
    };
    final page = await repository.getPersonCredits('nm1', cursor: 'abc');
    expect(page.nextCursor, isNull);
    final variables = (request.data as Map)['variables'] as Map;
    expect(variables['after'], 'abc');
  });

  test('the episodes of several roles in a series count once', () async {
    Map<String, Object?> credit(List<int> numbers) => {
      'node': {
        'episodeCredits': {
          'total': numbers.length,
          'edges': [
            for (final n in numbers)
              {
                'node': {
                  'title': {
                    'id': 'tt$n',
                    'titleText': {'text': 'Episode $n'},
                    'series': {
                      'episodeNumber': {'seasonNumber': 2, 'episodeNumber': n},
                    },
                  },
                },
              },
          ],
        },
      },
    };
    payload = {
      'data': {
        'name': {
          'credits': {
            'edges': [
              credit([3, 2]),
              credit([2, 1]),
            ],
          },
        },
      },
    };
    final page = await repository.getPersonEpisodes('nm1', 'tt9', ['actor']);
    expect([for (final e in page.items) e.episodeNumber], [3, 2, 1]);
    expect(page.items.first.seasonNumber, 2);
  });

  test('person IDs are checked before any request', () {
    expect(() => repository.getPerson('tt0133093'), throwsArgumentError);
    expect(calls, 0);
  });
}
