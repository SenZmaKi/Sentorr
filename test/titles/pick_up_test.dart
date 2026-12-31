import 'dart:io';

import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/watching/repository.dart';
import 'package:sentorr/watching/notifier.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/home/watch_activity.dart';
import 'package:sentorr/watching/next_episode.dart';
import 'package:sentorr/ui/shared/play_route.dart';

import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_history.dart';

import 'package:sentorr/following/marking.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_imdb.dart';

final _series = fakeTitle(2, series: true);
final _past = DateTime.now().subtract(const Duration(days: 30));

ImdbEpisode _episode(int n) => ImdbEpisode(
  title: ImdbTitle(id: 'tt92$n', title: 'Episode $n'),
  seasonNumber: 2,
  episodeNumber: n,
  releaseDate: ImdbDate(year: _past.year, month: _past.month, day: _past.day),
);

final _imdb = FakeImdbRepository(
  trending: [_series],
  seasons: {
    'tt2': [1, 2],
  },
  episodes: {
    'tt2/2': [_episode(1), _episode(2), _episode(3)],
  },
);

WatchEntry _watching(int n, {double progress = .5}) => WatchEntry.of(
  PlaybackItem(
    title: _episode(n).title,
    series: _series,
    season: 2,
    episode: n,
  ),
  position: Duration(minutes: (60 * progress).round()),
  duration: const Duration(hours: 1),
);

FollowedSeries _followed(int n, double progress) => FollowedSeries.upTo(
  _series,
  (season: 2, episode: n),
  progress: progress,
  watchedAt: DateTime.now(),
);

void main() {
  ProviderContainer container(
    List<WatchEntry> history,
    List<FollowedSeries> followed, [
    MemoryWatchHistory? repository,
  ]) {
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        imdbRepositoryProvider.overrideWithValue(_imdb),
        ...watchHistoryOverrides(history, repository),
        ...followedSeriesOverrides(followed),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  for (final cached in [false, true]) {
    test(
      'unrelated history saves do not reload caught-up action (cached: $cached)',
      () async {
        final repository = MemoryWatchHistory();
        if (cached) {
          repository.nextEpisodes[nextEpisodeKey(_series.id, 2, 3)] = null;
        }
        final c = container(
          [_watching(3, progress: 1)],
          [_followed(3, 1)],
          repository,
        );
        final labels = <String>[];
        final sub = c.listen(
          pickUpPresentationProvider(_series.id),
          (_, pick) => labels.add(pickUpLabel(pick)),
          fireImmediately: true,
        );
        addTearDown(sub.close);
        await c.read(pickUpProvider(_series.id).future);
        await c.pump();
        expect(labels.last, 'Caught up');
        labels.clear();
        final settled = c.read(pickUpProvider(_series.id).future);
        await c
            .read(watchHistoryProvider.notifier)
            .record(
              PlaybackItem(title: fakeTitle(99)),
              position: const Duration(minutes: 2),
              duration: const Duration(hours: 1),
            );
        await c.pump();
        expect(c.read(pickUpProvider(_series.id).future), same(settled));
        expect(labels, isNot(contains('Continue')));
        expect(
          pickUpLabel(c.read(pickUpPresentationProvider(_series.id))),
          'Caught up',
        );
      },
    );
  }

  test('saved next metadata renders on reopening without a lookup', () async {
    final repository = MemoryWatchHistory();
    final first = container([_watching(1, progress: 1)], [_followed(1, 1)]);
    await first
        .read(savedNextEpisodesProvider.notifier)
        .prepare(_watching(1).item);
    repository.nextEpisodes = Map.of(first.read(savedNextEpisodesProvider));
    final reopened = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...watchHistoryOverrides([_watching(1, progress: 1)], repository),
        ...followedSeriesOverrides([_followed(1, 1)]),
        // No IMDb override: any startup lookup would fail.
      ],
    );
    addTearDown(reopened.dispose);
    final entry = reopened.read(continueWatchingProvider).requireValue.single;
    expect(entry.id, 'tt922');
    expect(entry.position, Duration.zero);
    final play = reopened.read(pickUpProvider(_series.id)).requireValue;
    expect(play!.item!.id, entry.id);
    expect(reopened.read(pickUpProvider(_series.id)).isLoading, isFalse);
    expect(
      pickUpLabel(reopened.read(pickUpPresentationProvider(_series.id))),
      'Continue S2 E2',
    );
  });

  test(
    'next metadata round-trips on disk without adding watch history',
    () async {
      final directory = await Directory.systemTemp.createTemp('sentorr-next-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/history.json');
      final repository = WatchHistoryRepository(JsonFileStore(file));
      repository.nextEpisodes[nextEpisodeKey(_series.id, 2, 1)] = WatchEntry.of(
        _watching(2).item,
        position: Duration.zero,
        duration: const Duration(hours: 1),
      );
      repository.nextEpisodes[nextEpisodeKey(_series.id, 2, 3)] = null;
      await repository.save([_watching(1, progress: 1)]);
      final reopened = WatchHistoryRepository(JsonFileStore(file));
      final history = await reopened.load();
      expect(history.map((e) => e.id), ['tt921']);
      expect(
        reopened.nextEpisodes[nextEpisodeKey(_series.id, 2, 1)]!.id,
        'tt922',
      );
      expect(
        reopened.nextEpisodes.containsKey(nextEpisodeKey(_series.id, 2, 3)),
        isTrue,
      );
      expect(reopened.nextEpisodes[nextEpisodeKey(_series.id, 2, 3)], isNull);
    },
  );

  test(
    'finale stores absence and removing history clears next metadata',
    () async {
      final c = container([_watching(3, progress: 1)], [_followed(3, 1)]);
      await c
          .read(savedNextEpisodesProvider.notifier)
          .prepare(_watching(3).item);
      final key = nextEpisodeKey(_series.id, 2, 3);
      expect(c.read(savedNextEpisodesProvider).containsKey(key), isTrue);
      expect(c.read(savedNextEpisodesProvider)[key], isNull);
      expect(c.read(continueWatchingProvider).requireValue, isEmpty);
      await c.read(watchHistoryProvider.notifier).remove(_series.id);
      expect(c.read(savedNextEpisodesProvider).containsKey(key), isFalse);
    },
  );

  test('resume state is available synchronously on reopening', () {
    final c = container([_watching(1)], [_followed(1, .5)]);
    final pick = c.read(pickUpPresentationProvider(_series.id));
    expect(pickUpLabel(pick), 'Resume S2 E1');
    expect(c.read(pickUpProvider(_series.id)).isLoading, isFalse);
    expect(c.read(continueWatchingProvider).requireValue.single.id, 'tt921');
  });

  test('empty async pickup cannot hide saved resume state', () {
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...watchHistoryOverrides([_watching(1)]),
        ...followedSeriesOverrides([_followed(1, .5)]),
        pickUpProvider(_series.id).overrideWith((ref) => null),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(pickUpProvider(_series.id)).requireValue, isNull);
    expect(
      pickUpLabel(c.read(pickUpPresentationProvider(_series.id))),
      'Resume S2 E1',
    );
  });

  test('empty async pickup keeps Continue until metadata resolves', () async {
    var resolve = false;
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        imdbRepositoryProvider.overrideWithValue(_imdb),
        ...watchHistoryOverrides([_watching(1, progress: 1)]),
        ...followedSeriesOverrides([_followed(1, 1)]),
        pickUpProvider(_series.id).overrideWith(
          (ref) => resolve ? pickUpFor(_imdb, followed: _followed(1, 1)) : null,
        ),
      ],
    );
    addTearDown(c.dispose);
    final labels = <String>[];
    final sub = c.listen(
      pickUpPresentationProvider(_series.id),
      (_, pick) => labels.add(pickUpLabel(pick)),
      fireImmediately: true,
    );
    addTearDown(sub.close);
    expect(labels, ['Continue']);
    resolve = true;
    c.invalidate(pickUpProvider(_series.id));
    await c.read(pickUpProvider(_series.id).future);
    await c.pump();
    expect(labels.last, 'Continue S2 E2');
    expect(labels, isNot(contains('Play')));
  });

  test(
    'finished episode continues an old series with an unwatched episode',
    () async {
      final c = container([_watching(1, progress: 1)], [_followed(1, 1)]);
      final sub = c.listen(continueWatchingProvider, (_, _) {});
      addTearDown(sub.close);
      expect(
        pickUpLabel(c.read(pickUpPresentationProvider(_series.id))),
        'Continue',
      );
      expect(c.read(continueWatchingProvider).requireValue, isEmpty);
      await c
          .read(savedNextEpisodesProvider.notifier)
          .prepare(_watching(1).item);
      await c.read(pickUpProvider(_series.id).future);
      final entry = c.read(continueWatchingProvider).requireValue.single;
      expect(entry.id, 'tt922');
      expect(entry.position, Duration.zero);
      expect(
        pickUpLabel(c.read(pickUpPresentationProvider(_series.id))),
        'Continue S2 E2',
      );
    },
  );

  test(
    'series finale disappears and older paused episodes stay hidden',
    () async {
      final c = container(
        [_watching(3, progress: 1), _watching(1)],
        [_followed(3, 1)],
      );
      final sub = c.listen(continueWatchingProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(pickUpProvider(_series.id).future);
      expect(c.read(continueWatchingProvider).requireValue, isEmpty);
    },
  );

  test('nothing to pick up for a title not started', () async {
    expect(await pickUpFor(_imdb), isNull);
    expect(
      await pickUpFor(
        _imdb,
        followed: followedOnly(_series, season: 2, episode: 3),
      ),
      isNull,
    );
  });

  test('a movie left partway resumes', () async {
    final entry = WatchEntry.of(
      PlaybackItem(title: fakeTitle(1)),
      position: const Duration(minutes: 20),
      duration: const Duration(hours: 1),
    );
    final pick = (await pickUpFor(_imdb, entry: entry))!;
    expect(pick.resume, isTrue);
    expect(pick.item!.id, 'tt1');
    expect(pick.season, isNull);
  });

  test('the furthest episode left partway resumes in its season', () async {
    final pick = (await pickUpFor(
      _imdb,
      entry: _watching(2),
      followed: _followed(2, .5),
    ))!;
    expect(pick.resume, isTrue);
    expect(pick.item!.episode, 2);
    expect(pick.season, 2);
  });

  test('a seen episode continues to the next', () async {
    final pick = (await pickUpFor(
      _imdb,
      // An earlier episode left partway gives way to where they got to.
      entry: _watching(1),
      followed: _followed(2, .9),
    ))!;
    expect(pick.resume, isFalse);
    expect(pick.item!.id, 'tt923');
    expect(pick.season, 2);
  });

  test('an unseen furthest episode with no position plays again', () async {
    final pick = (await pickUpFor(_imdb, followed: _followed(2, .3)))!;
    expect(pick.item!.id, 'tt922');
  });

  test('a caught-up series has nothing to play but keeps its season', () async {
    final pick = (await pickUpFor(_imdb, followed: _followed(3, 1)))!;
    expect(pick.item, isNull);
    expect(pick.season, 2);
  });

  test(
    'a saved caught-up of a running series sees a newly aired episode',
    () async {
      final repository = MemoryWatchHistory();
      repository.nextEpisodes[nextEpisodeKey(_series.id, 2, 3)] = null;
      final c = ProviderContainer(
        overrides: [
          ...watchListsOverrides(),
          imdbRepositoryProvider.overrideWithValue(
            FakeImdbRepository(
              seasons: {
                'tt2': [1, 2],
              },
              episodes: {
                'tt2/2': [_episode(1), _episode(2), _episode(3), _episode(4)],
              },
            ),
          ),
          ...watchHistoryOverrides([_watching(3, progress: 1)], repository),
          ...followedSeriesOverrides([_followed(3, 1)]),
        ],
      );
      addTearDown(c.dispose);
      final pick = await c.read(pickUpProvider(_series.id).future);
      expect(pick!.item!.episode, 4);
    },
  );

  group('released episodes IMDb lists without a date', () {
    ImdbEpisode undated(int n) => ImdbEpisode(
      title: ImdbTitle(id: 'tt93$n', title: 'Episode $n'),
      episodeNumber: n,
    );
    Future<String?> next(Map<int, List<ImdbEpisode>> seasons) async {
      final pick = await pickUpFor(
        FakeImdbRepository(
          trending: [_series],
          seasons: {'tt2': seasons.keys.toList()},
          episodes: {
            for (final MapEntry(:key, :value) in seasons.entries)
              'tt2/$key': value,
          },
        ),
        followed: _followed(1, 1),
      );
      return pickUpLabel(pick);
    }

    test('come next when a later one is out', () async {
      expect(
        await next({
          2: [_episode(1), undated(2), _episode(3)],
        }),
        'Continue S2 E2',
      );
    });

    test('come next when a later season is out, and wait otherwise', () async {
      expect(
        await next({
          2: [_episode(1), undated(2)],
          3: [_episode(1)],
        }),
        'Continue S2 E2',
      );
      expect(
        await next({
          2: [_episode(1), undated(2)],
        }),
        'Caught up',
      );
    });
  });

  test('an episode marked watched after stopping partway is done', () async {
    final entry = _watching(2);
    final pick = await pickUpFor(
      _imdb,
      entry: entry,
      followed: _followed(2, 1),
    );
    expect(pickUpLabel(pick), 'Continue S2 E3');
    // Opened again since, it resumes.
    final again = localPickUp(
      _watching(2),
      FollowedSeries.upTo(_series, (
        season: 2,
        episode: 2,
      ), watchedAt: DateTime.now().subtract(const Duration(hours: 1))),
    );
    expect(pickUpLabel(again), 'Resume S2 E2');
  });

  group('a rewatch', () {
    Future<String> label(List<WatchEntry> history, [WatchEntry? last]) async {
      final seen = _followed(3, 1);
      final since = DateTime.now();
      var followed = rewatchedFromStart(seen, since, () => 1, restart: true)!;
      if (last != null) {
        followed = played(
          followed,
          last.item,
          last.position,
          last.progress,
          since,
          () => 2,
        )!;
      }
      final c = ProviderContainer(
        overrides: [
          ...watchListsOverrides([
            ListEntry(
              title: _series,
              status: WatchStatus.rewatching,
              updatedAt: since,
            ),
          ]),
          imdbRepositoryProvider.overrideWithValue(_imdb),
          ...watchHistoryOverrides([?last, ...history]),
          ...followedSeriesOverrides([followed]),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(pickUpPresentationProvider(_series.id), (_, _) {});
      addTearDown(sub.close);
      await c.read(pickUpProvider(_series.id).future);
      await c.pump();
      return pickUpLabel(sub.read());
    }

    WatchEntry old(int n) => WatchEntry.of(
      _watching(n).item,
      position: const Duration(minutes: 60),
      duration: const Duration(hours: 1),
      at: _past,
    );

    test('starts over, then carries on from what it last played', () async {
      final before = [old(3), old(2), old(1)];
      expect(await label(before), startsWith('Continue S'));
      expect(await label(before, _watching(1)), 'Resume S2 E1');
      expect(await label(before, _watching(1, progress: 1)), 'Continue S2 E2');
    });
  });

  test('an episode of a series taken off the lists starts over', () async {
    final c = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...watchHistoryOverrides([_watching(1)]),
        ...followedSeriesOverrides(),
      ],
    );
    addTearDown(c.dispose);
    final id = _watching(1).id;
    final sub = c.listen(partlyWatchedProvider(id), (_, _) {});
    addTearDown(sub.close);
    expect(c.read(partlyWatchedProvider(id)), isNotNull);
    final lists = c.read(watchListsProvider.notifier);
    await lists.set(_series, WatchStatus.watching);
    await lists.set(_series, null);
    await c.pump();
    expect(c.read(partlyWatchedProvider(id)), isNull);
  });
}
