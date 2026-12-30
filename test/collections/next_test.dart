import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/collections/next.dart';
import 'package:sentorr/collections/providers.dart';
import 'package:sentorr/collections/repository.dart';
import 'package:sentorr/collections/watched.dart';
import 'package:sentorr/home/continue_rows.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';

/// tt1 to tt4 are one collection, tt4 not out yet; anything else is alone.
class _Collections implements Collections {
  @override
  Future<MovieCollection?> of(String imdbId) async {
    if (imdbId == 'tt9') throw StateError('down');
    final collection = MovieCollection(
      id: 295,
      name: 'Pirates',
      titles: [for (var i = 1; i <= 4; i++) fakeTitle(i)],
      released: {'tt1', 'tt2', 'tt3'},
    );
    return collection.titles.any((t) => t.id == imdbId) ? collection : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final now = DateTime.now();
  WatchEntry watched(int n, {double fraction = 1, int daysAgo = 1}) =>
      WatchEntry.of(
        PlaybackItem(title: fakeTitle(n)),
        position: Duration(minutes: (100 * fraction).round()),
        duration: const Duration(minutes: 100),
        at: now.subtract(Duration(days: daysAgo)),
      );
  ProviderContainer container(
    List<WatchEntry> history, [
    Map<int, WatchStatus> lists = const {},
  ]) {
    final c = ProviderContainer(
      overrides: [
        collectionsProvider.overrideWithValue(_Collections()),
        ...watchHistoryOverrides(history),
        ...followedSeriesOverrides(),
        ...watchListsOverrides([
          for (final MapEntry(:key, :value) in lists.entries)
            ListEntry(title: fakeTitle(key), status: value, updatedAt: now),
        ]),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<List<String>> next(
    List<WatchEntry> history, [
    Map<int, WatchStatus> lists = const {},
  ]) async => [
    for (final f in await container(
      history,
      lists,
    ).read(nextInCollectionsProvider.future))
      f.title.id,
  ];

  test('finishing a film brings the next one', () async {
    expect(await next([watched(1)]), ['tt2']);
    // One that is planned is still next; one already seen is passed over.
    expect(await next([watched(1)], {2: WatchStatus.planned}), ['tt2']);
    expect(await next([watched(1)], {2: WatchStatus.completed}), ['tt3']);
    expect(await next([watched(2), watched(1, daysAgo: 2)]), ['tt3']);
  });

  test('nothing is next once caught up, set aside or long ago', () async {
    // The fourth is not out.
    expect(await next([watched(3)]), isEmpty);
    expect(await next([watched(1)], {2: WatchStatus.dropped}), isEmpty);
    expect(await next([watched(1, daysAgo: 90)]), isEmpty);
    expect(await next([watched(1, fraction: .5)]), isEmpty);
    // Already started: it is on the shelf as itself.
    expect(await next([watched(2, fraction: .5), watched(1)]), isEmpty);
  });

  test('a collection that cannot be read does not hide the others', () async {
    expect(await next([watched(9), watched(8), watched(1)]), ['tt2']);
  });

  test('the next film joins Continue watching until dropped', () async {
    final c = container([watched(1)]);
    final sub = c.listen(continueRowsProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(nextInCollectionsProvider.future);
    await c.pump();
    final row = c.read(continueRowsProvider).single;
    expect(row.collection, 'Pirates');
    expect(row.entry!.id, 'tt2');
    expect(row.entry!.position, Duration.zero);

    await c
        .read(watchListsProvider.notifier)
        .set(fakeTitle(2), WatchStatus.dropped);
    await c.read(nextInCollectionsProvider.future);
    await c.pump();
    expect(c.read(continueRowsProvider), isEmpty);
  });

  test('unmarking clears films seen by history alone', () async {
    final c = container([watched(1)], {2: WatchStatus.completed});
    bool seen(int n) => c.read(movieSeenProvider('tt$n'));
    expect([seen(1), seen(2), seen(3)], [true, true, false]);
    final lists = c.read(watchListsProvider.notifier);
    final collection = (await _Collections().of('tt1'))!;
    await lists.uncompleteCollection(collection, c.read(watchHistoryProvider));
    expect([seen(1), seen(2), seen(3)], [false, false, false]);
    await lists.completeCollection(collection);
    expect([seen(1), seen(2), seen(3), seen(4)], [true, true, true, false]);
  });
}
