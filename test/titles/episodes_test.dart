import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/titles/episodes.dart';

import '../support/fake_imdb.dart';

class _GrowingSeason extends FakeImdbRepository {
  int count = 1;
  bool failing = false;
  final refreshes = <bool>[];

  @override
  Future<ImdbPage<ImdbEpisode>> getEpisodes(
    String id,
    int seasonNumber, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    refreshes.add(refresh);
    if (failing) throw const ImdbException('down');
    return ImdbPage(
      items: [
        for (var n = 1; n <= count; n++)
          ImdbEpisode(
            title: ImdbTitle(id: 'tt$n', title: 'Episode $n'),
            seasonNumber: seasonNumber,
            episodeNumber: n,
          ),
      ],
      total: count,
    );
  }
}

void main() {
  test('a season shown again gains new episodes, and keeps what it has when '
      'the check fails', () async {
    final imdb = _GrowingSeason();
    final container = ProviderContainer(
      overrides: [imdbRepositoryProvider.overrideWithValue(imdb)],
    );
    addTearDown(container.dispose);
    final provider = seasonEpisodesProvider(('tt9', 1));
    container.read(provider);
    await pumpEventQueue();
    expect(container.read(provider).items, hasLength(1));

    final season = container.read(provider.notifier);
    imdb.count = 2;
    await season.revalidate();
    expect(container.read(provider).items, hasLength(1), reason: 'just asked');
    await season.revalidate(olderThan: Duration.zero);
    expect(container.read(provider).items, hasLength(2));
    expect(imdb.refreshes, [false, true]);

    imdb.failing = true;
    await season.revalidate(olderThan: Duration.zero);
    expect(container.read(provider).items, hasLength(2));
    expect(container.read(provider).error, isNull);
  });
}
