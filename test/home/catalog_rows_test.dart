import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/home/catalog_rows.dart';
import 'package:sentorr/home/more_like.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';

class _Imdb extends FakeImdbRepository {
  final refreshes = <bool>[];

  @override
  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) {
    refreshes.add(refresh);
    return super.searchTitles(filters, limit: limit);
  }
}

void main() {
  test('a refresh skips the cache once, for the rows it named', () async {
    final imdb = _Imdb();
    final c = ProviderContainer(
      overrides: [imdbRepositoryProvider.overrideWithValue(imdb)],
    );
    addTearDown(c.dispose);
    final row = catalogRowProvider(CatalogRow.popularMovies);
    final sub = c.listen(row, (_, _) {});
    addTearDown(sub.close);
    await c.read(row.future);
    c.read(catalogRenewalProvider).add(CatalogRow.popularMovies);
    c.invalidate(row);
    await c.read(row.future);
    c.invalidate(row);
    await c.read(row.future);
    expect(imdb.refreshes, [false, true, false]);
  });

  test('the More like row keeps its title while others are watched', () async {
    final c = ProviderContainer(
      overrides: [...watchHistoryOverrides(), ...followedSeriesOverrides()],
    );
    addTearDown(c.dispose);
    final sub = c.listen(moreLikeSeedProvider, (_, _) {});
    addTearDown(sub.close);
    Future<void> watch(int n) => c
        .read(watchHistoryProvider.notifier)
        .record(
          PlaybackItem(title: fakeTitle(n)),
          position: const Duration(minutes: 30),
          duration: const Duration(hours: 1),
        );
    expect(c.read(moreLikeSeedProvider), isNull);
    await watch(1);
    final seed = c.read(moreLikeSeedProvider);
    expect(seed!.id, 'tt1');
    for (var n = 2; n < 7; n++) {
      await watch(n);
      expect(c.read(moreLikeSeedProvider)!.id, seed.id);
    }
    c.invalidate(moreLikeSeedProvider);
    expect(c.read(moreLikeSeedProvider)!.id, isNot('tt1'));
  });
}
