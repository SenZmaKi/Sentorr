import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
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

  test('a long season from its start loads a bounded window', () async {
    final imdb = _PagedImdb();
    final builder = QueueBuilder(imdb, (id) => imdb.getTitleDetails(id));
    final queue = await builder.resolve(PlayTitle(_series), CancelToken());
    expect(queue.current.episode, 1);
    expect(queue.items, hasLength(100));
    expect(imdb.requested, hasLength(2));
  });
}
