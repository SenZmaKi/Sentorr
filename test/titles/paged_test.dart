import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/imdb/providers.dart';
import 'package:sentorr/titles/person.dart';

import '../support/fake_imdb.dart';

ImdbFilmCredit _credit(int n) => ImdbFilmCredit(
  title: fakeTitle(n, year: 2000 + n),
  categoryId: 'actor',
  category: 'Actor',
);

/// Credits come one to a page; [failAt] fails that page.
class _Credits extends FakeImdbRepository {
  int? failAt;

  @override
  Future<ImdbPersonDetails> getPerson(
    String id, {
    int photoLimit = 20,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPersonDetails(
    id: id,
    name: 'Ada',
    credits: [_credit(1)],
    creditTotal: 4,
    creditsCursor: '2',
  );

  @override
  Future<ImdbPage<ImdbFilmCredit>> getPersonCredits(
    String id, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    final n = int.parse(cursor!);
    if (n == failAt) throw const ImdbException('down');
    return ImdbPage(
      items: [_credit(n)],
      nextCursor: n < 4 ? '${n + 1}' : null,
      total: 4,
    );
  }
}

void main() {
  test('the rest of a filmography follows, and goes on from a page that '
      'failed', () async {
    final imdb = _Credits()..failAt = 3;
    final container = ProviderContainer(
      overrides: [imdbRepositoryProvider.overrideWithValue(imdb)],
    );
    addTearDown(container.dispose);
    final provider = personCreditsProvider('nm1');
    container.listen(provider, (_, _) {});
    await container.read(personDetailsProvider('nm1').future);
    container.read(provider);
    await pumpEventQueue();
    var credits = container.read(provider);
    expect([for (final c in credits.items) c.title.id], ['tt2', 'tt1']);
    expect(credits.error, isNotNull);
    expect(credits.countLabel, '2 of 4');

    imdb.failAt = null;
    await container.read(provider.notifier).loadRest();
    credits = container.read(provider);
    expect(
      [for (final c in credits.items) c.title.id],
      ['tt4', 'tt3', 'tt2', 'tt1'],
    );
    expect(credits.hasMore, isFalse);
    expect(credits.countLabel, '4');
  });
}
