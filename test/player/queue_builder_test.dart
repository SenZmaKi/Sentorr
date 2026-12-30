import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/queue_builder.dart';

import '../support/fake_imdb.dart';

final _series = fakeTitle(2, series: true);

ImdbEpisode _episode(int n) => ImdbEpisode(
  title: ImdbTitle(id: 'tt2e$n', title: 'Episode $n'),
  seasonNumber: 1,
  episodeNumber: n,
);

/// A long season served 50 episodes per page, as IMDb pages it.
class _PagedImdb extends FakeImdbRepository {
  _PagedImdb()
    : super(
        trending: [_series],
        seasons: {
          'tt2': [1, 2],
        },
      );

  final requested = <String?>[];

  @override
  Future<ImdbPage<ImdbEpisode>> getEpisodes(
    String id,
    int seasonNumber, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    requested.add(cursor);
    final start = int.parse(cursor ?? '0');
    final end = (start + limit).clamp(0, 300);
    return ImdbPage(
      items: [for (var n = start + 1; n <= end; n++) _episode(n)],
      nextCursor: end < 300 ? '$end' : null,
    );
  }
}

void main() {
  test('a late episode of a long season continues to the next one', () async {
    final imdb = _PagedImdb();
    final builder = QueueBuilder(imdb, (id) => imdb.getTitleDetails(id));
    final queue = await builder.resolve(
      PlayEpisode(_series, _episode(180)),
      CancelToken(),
    );
    expect(queue.current.episode, 180);
    expect(queue.items[queue.index + 1].episode, 181);
  });

  group('a movie', () {
    final titles = [for (var i = 1; i <= 8; i++) fakeTitle(i)];
    final imdb = FakeImdbRepository(trending: titles);
    final collection = MovieCollection(
      id: 1,
      name: 'Collection',
      titles: [titles[1], titles[0], titles[5], titles[6]],
      released: {'tt2', 'tt1', 'tt6'},
    );
    Future<List<String>> queued(
      Future<MovieCollection?> Function(String id) collection,
    ) async {
      final queue = await QueueBuilder(
        imdb,
        (id) => imdb.getTitleDetails(id),
        collection: collection,
      ).resolve(PlayTitle(titles[0]), CancelToken());
      expect(queue.current.id, 'tt1');
      return [for (final i in queue.items) i.id];
    }

    test('plays within its collection, then what is like it', () async {
      // Earlier films stay reachable, as earlier episodes do; tt7 is not
      // out yet.
      expect(await queued((_) async => collection), [
        'tt2',
        'tt1',
        'tt6',
        'tt3',
        'tt4',
        'tt5',
      ]);
    });

    test('still queues recommendations when its collection fails', () async {
      expect(await queued((_) async => throw StateError('down')), [
        'tt1',
        'tt2',
        'tt3',
        'tt4',
        'tt5',
      ]);
    });
  });

  test('a long season from its start loads a bounded window', () async {
    final imdb = _PagedImdb();
    final builder = QueueBuilder(imdb, (id) => imdb.getTitleDetails(id));
    final queue = await builder.resolve(PlayTitle(_series), CancelToken());
    expect(queue.current.episode, 1);
    expect(queue.items, hasLength(100));
    expect(imdb.requested, hasLength(2));
  });

  test('a queue ending mid-season continues that season first', () async {
    final imdb = _PagedImdb();
    final builder = QueueBuilder(imdb, (id) => imdb.getTitleDetails(id));
    final queue = await builder.resolve(
      PlayEpisode(_series, _episode(100)),
      CancelToken(),
    );
    expect(queue.current.episode, 100);
    var extended = queue;
    if (queue.next == null) {
      expect(queue.canExtend, isTrue);
      extended = await builder.extend(queue, CancelToken());
    }
    expect(extended.items[extended.index + 1].episode, 101);
    expect(extended.items[extended.index + 1].season, 1);
    while (extended.items.last.episode != 300) {
      extended = await builder.extend(extended, CancelToken());
    }
    expect(
      [for (final i in extended.items) i.episode],
      [for (var n = extended.items.first.episode!; n <= 300; n++) n],
    );
  });

  test('the queue stops at the first episode still to air', () async {
    ImdbEpisode dated(int n, int year) => ImdbEpisode(
      title: ImdbTitle(id: 'tt2e$n', title: 'Episode $n'),
      seasonNumber: 1,
      episodeNumber: n,
      releaseDate: ImdbDate(year: year, month: 1, day: 1),
    );
    final imdb = FakeImdbRepository(
      trending: [_series],
      seasons: {
        'tt2': [1],
      },
      episodes: {
        'tt2/1': [dated(1, 2020), dated(2, 2020), dated(3, 2999)],
      },
    );
    final builder = QueueBuilder(imdb, (id) => imdb.getTitleDetails(id));
    final queue = await builder.resolve(
      PlayEpisode(_series, dated(2, 2020)),
      CancelToken(),
    );
    expect(queue.items, hasLength(2));
    expect(queue.next, isNull);
    expect(queue.canExtend, isFalse);
    expect(queue.upcoming?.episodeNumber, 3);
  });
}
