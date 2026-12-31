import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/home/continue_rows.dart';
import 'package:sentorr/home/watch_activity.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/marking.dart';
import 'package:sentorr/watching/next_episode.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';

void main() {
  test(
    'known cards stay visible while individual series resolve in place',
    () async {
      final series = fakeTitle(2, series: true);
      final other = fakeTitle(4, series: true);
      final first = Completer<PickUp?>();
      final second = Completer<PickUp?>();
      final movie = WatchEntry.of(
        PlaybackItem(title: fakeTitle(1)),
        position: const Duration(minutes: 5),
        duration: const Duration(hours: 1),
        at: DateTime(2026, 10, 24),
      );
      final c = ProviderContainer(
        overrides: [
          ...watchListsOverrides(),
          ...watchHistoryOverrides([movie]),
          ...followedSeriesOverrides([
            following(series, episode: 2, watchedAt: DateTime(2026, 10, 23)),
            following(other, episode: 8, watchedAt: DateTime(2026, 10, 22)),
          ]),
          pickUpProvider(series.id).overrideWith((ref) => first.future),
          pickUpProvider(other.id).overrideWith((ref) => second.future),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(continueRowsProvider, (_, _) {});
      addTearDown(sub.close);
      final initial = c.read(continueRowsProvider);
      expect(initial.map((r) => r.title.id), [movie.id, series.id, other.id]);
      expect(initial.first.entry, movie);
      expect(initial[1].entry, isNull);
      final next = PlaybackItem(
        title: fakeTitle(23),
        series: series,
        season: 1,
        episode: 3,
      );
      first.complete(PickUp(season: 1, item: next));
      await c.read(pickUpProvider(series.id).future);
      await c.pump();
      final ready = c.read(continueRowsProvider);
      expect(ready.map((r) => r.title.id), initial.map((r) => r.title.id));
      expect(ready[1].entry!.item.id, next.id);
      second.complete(const PickUp(season: 1));
      await c.read(pickUpProvider(other.id).future);
      await c.pump();
      expect(c.read(continueRowsProvider).map((r) => r.title.id), [
        movie.id,
        series.id,
      ]);
    },
  );

  test(
    'failed series retains a retry row instead of disappearing as caught up',
    () async {
      final series = fakeTitle(2, series: true);
      var attempts = 0;
      final c = ProviderContainer(
        overrides: [
          ...watchListsOverrides(),
          ...watchHistoryOverrides(),
          ...followedSeriesOverrides([following(series, episode: 8)]),
          pickUpProvider(series.id).overrideWith((ref) async {
            if (++attempts == 1) throw StateError('offline');
            return const PickUp(season: 1);
          }),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(continueRowsProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(pickUpProvider(series.id).future).catchError((_) => null);
      await c.pump();
      expect(c.read(continueRowsProvider).single.error, isA<StateError>());
      c.invalidate(pickUpProvider(series.id));
      await c.read(pickUpProvider(series.id).future);
      await c.pump();
      expect(c.read(continueRowsProvider), isEmpty);
      expect(attempts, 2);
    },
  );

  test('paused, dropped and planned series stay off the shelf', () async {
    final series = fakeTitle(2, series: true);
    final next = PlaybackItem(
      title: fakeTitle(23),
      series: series,
      season: 1,
      episode: 3,
    );
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...watchHistoryOverrides(),
        ...followedSeriesOverrides([following(series, episode: 2)]),
        pickUpProvider(series.id)
            .overrideWith((ref) async => PickUp(season: 1, item: next)),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(continueRowsProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(pickUpProvider(series.id).future);
    await c.pump();
    expect(c.read(continueRowsProvider).single.title.id, series.id);
    final lists = c.read(watchListsProvider.notifier);
    for (final status in [
      WatchStatus.paused,
      WatchStatus.dropped,
      WatchStatus.planned,
    ]) {
      await lists.set(series, status);
      await c.pump();
      expect(c.read(continueRowsProvider), isEmpty, reason: status.name);
    }
    await lists.set(series, WatchStatus.watching);
    await c.read(pickUpProvider(series.id).future);
    await c.pump();
    expect(c.read(continueRowsProvider).single.title.id, series.id);
  });

  test('a season marked unwatched comes before the saved next episode', () {
    final show = fakeTitle(2, series: true);
    final repository = MemoryWatchHistory();
    repository.nextEpisodes[nextEpisodeKey(show.id, 2, 3)] = WatchEntry.of(
      PlaybackItem(title: fakeTitle(24), series: show, season: 2, episode: 4),
      position: Duration.zero,
      duration: const Duration(hours: 1),
    );
    List<String> shown(FollowedSeries s) {
      final c = ProviderContainer(
        overrides: [
          ...watchListsOverrides(),
          ...watchHistoryOverrides(const [], repository),
          ...followedSeriesOverrides([s]),
        ],
      );
      addTearDown(c.dispose);
      return [for (final e in c.read(continueWatchingProvider).value!) e.id];
    }

    final at = following(show, season: 2, episode: 3);
    expect(shown(at), ['tt24']);
    expect(shown(unmarkedSeasons(at, [1], DateTime.now(), () => 1)!), isEmpty);
  });

  test('a rewatch shows its own place, not the furthest episode', () async {
    final show = fakeTitle(2, series: true);
    final repository = MemoryWatchHistory();
    WatchEntry at(int n, Duration position) => WatchEntry.of(
      PlaybackItem(
        title: fakeTitle(20 + n),
        series: show,
        season: 1,
        episode: n,
      ),
      position: position,
      duration: const Duration(hours: 1),
      at: DateTime(2026, 6, 2),
    );
    repository.nextEpisodes[nextEpisodeKey(show.id, 1, 8)] = at(
      9,
      Duration.zero,
    );
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides([
          ListEntry(
            title: show,
            status: WatchStatus.rewatching,
            updatedAt: DateTime(2026, 6),
          ),
        ]),
        ...watchHistoryOverrides([
          at(2, const Duration(minutes: 20)),
        ], repository),
        ...followedSeriesOverrides([
          played(
            following(show, episode: 8, watchedAt: DateTime(2026, 5)),
            at(2, Duration.zero).item,
            const Duration(minutes: 20),
            1 / 3,
            DateTime(2026, 6, 2),
            () => 1,
          )!,
        ]),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(continueRowsProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(pickUpProvider(show.id).future);
    await c.pump();
    final row = c.read(continueRowsProvider).single;
    expect(row.entry!.item.episode, 2);
    expect(row.at, DateTime(2026, 6, 2));
  });
}
