import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/repository.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/tmdb/client.dart';

import '../support/fake_imdb.dart';
import '../support/fake_paths.dart';
import '../support/json_adapter.dart';

/// Films by TMDB id: IMDb id and release date.
const _films = {
  '20': ('tt2', '2006-07-06'),
  '10': ('tt1', '2003-07-09'),
  '30': ('tt3', '2999-01-01'),
  '40': (null, null),
};

void main() {
  late File file;
  late JsonAdapter tmdb;
  late DateTime now;
  var down = false;

  setUp(() async {
    file = (await temporaryAppPaths()).collectionsFile;
    now = DateTime(2026, 12, 30);
    down = false;
    tmdb = JsonAdapter((request) {
      if (down) return (503, {});
      final id = request.uri.pathSegments.last;
      if (request.uri.path.contains('/collection/')) {
        return (
          200,
          {
            'id': 295,
            'parts': [
              for (final id in _films.keys) {'id': int.parse(id)},
            ],
          },
        );
      }
      final film =
          _films[id] ?? _films.values.where((f) => f.$1 == id).firstOrNull;
      if (film == null) {
        // tt5 is a movie of its own; anything else TMDB lacks.
        return id == 'tt5' ? (200, {'id': 5, 'imdb_id': 'tt5'}) : (404, {});
      }
      return (
        200,
        {
          'id': 1,
          'imdb_id': film.$1,
          'release_date': film.$2 ?? '',
          'belongs_to_collection': {'id': 295, 'name': 'Pirates'},
        },
      );
    });
  });

  Collections open() {
    final store = JsonFileStore(file);
    addTearDown(() => store.flushed);
    return Collections(
      store,
      TmdbClient(tmdb.dio, token: 'token'),
      FakeImdbRepository(trending: [for (var i = 1; i <= 5; i++) fakeTitle(i)]),
      now: () => now,
    );
  }

  test('a movie brings its whole collection in release order', () async {
    final collection = (await open().of('tt2'))!;
    expect(collection.name, 'Pirates');
    expect([for (final t in collection.titles) t.id], ['tt1', 'tt2', 'tt3']);
    expect(collection.released, {'tt1', 'tt2'});
    // The announced film is not offered to play.
    expect([for (final t in collection.after('tt1')) t.id], ['tt2']);
  });

  test('what was learned survives a launch and is asked monthly', () async {
    final first = open();
    await first.of('tt2');
    await first.saved;
    final asked = tmdb.requests.length;

    // Another film of the collection, on another launch: nothing to ask.
    expect((await open().of('tt1'))!.titles, hasLength(3));
    expect(tmdb.requests, hasLength(asked));

    now = now.add(const Duration(days: 31));
    expect((await open().of('tt1'))!.titles, hasLength(3));
    expect(tmdb.requests.length, greaterThan(asked));
  });

  test('an outage falls back on what is known, however old', () async {
    final first = open();
    await first.of('tt2');
    await first.saved;
    now = now.add(const Duration(days: 31));
    down = true;
    expect((await open().of('tt2'))!.titles, hasLength(3));
  });

  test('a film alone or unknown to TMDB has no collection', () async {
    final collections = open();
    expect(await collections.of('tt5'), isNull);
    expect(await collections.of('tt99'), isNull);
    final asked = tmdb.requests.length;
    expect(await collections.of('tt99'), isNull);
    expect(tmdb.requests, hasLength(asked));
  });

  test('learning stops at an outage and resumes after it', () async {
    final collections = open();
    final ids = ['tt1', 'tt2', for (var i = 10; i < 40; i++) 'tt$i'];
    down = true;
    expect(await collections.learn(ids), isFalse);
    expect(tmdb.requests.length, lessThan(10));
    expect(collections.places, isEmpty);

    down = false;
    expect(await collections.learn(ids), isTrue);
    expect(collections.places.keys, {'tt1', 'tt2'});
  });
}
