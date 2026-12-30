import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/tracked.dart';
import 'package:sentorr/home/series_updates.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/ui/pages/lists/list_sections.dart';

import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_imdb.dart';

ImdbDate _date(DateTime d) =>
    ImdbDate(year: d.year, month: d.month, day: d.day);

ImdbEpisode _episode(int season, int n, DateTime aired) => ImdbEpisode(
  title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $n'),
  seasonNumber: season,
  episodeNumber: n,
  releaseDate: _date(aired),
);

void main() {
  final today = DateTime.now();
  DateTime ago(int days) => today.subtract(Duration(days: days));

  ProviderContainer container(
    FakeImdbRepository imdb, [
    List<FollowedSeries>? followed,
  ]) {
    final c = ProviderContainer(
      overrides: [
        imdbRepositoryProvider.overrideWithValue(imdb),
        ...followedSeriesOverrides(
          followed ??
              [
                for (final t in imdb.trending)
                  following(t, season: 99, episode: 1),
              ],
        ),
        ...watchingOverrides([
          for (final s in followed ?? const <FollowedSeries>[]) s.series,
          ...imdb.trending,
        ]),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Waits for every series' check.
  Future<void> settle(ProviderContainer c) async {
    final sub = c.listen(newReleasesProvider, (_, _) {});
    addTearDown(sub.close);
    for (final s in c.read(newsSeriesProvider)) {
      await c
          .read(seriesUpdateProvider(s.id).future)
          .then((_) {}, onError: (_) {});
    }
    await c.pump();
  }

  test('an announced season falls back to the latest aired episode', () async {
    final series = fakeTitle(1, series: true);
    final c = container(
      FakeImdbRepository(
        trending: [series],
        seasons: {
          'tt1': [1, 2, 3],
        },
        episodes: {
          'tt1/3': [_episode(3, 1, today.add(const Duration(days: 60)))],
          'tt1/2': [_episode(2, 1, ago(20)), _episode(2, 2, ago(6))],
        },
      ),
    );
    await settle(c);
    final update = c.read(releaseCheckProvider).updates['tt1']!;
    expect(update.season, 2);
    expect(update.episode.episodeNumber, 2);
    expect(
      update.premiered,
      DateTime(ago(20).year, ago(20).month, ago(20).day),
    );
  });

  test('new seasons keep only recent second-or-later seasons', () async {
    final recent = fakeTitle(1, series: true);
    final stale = fakeTitle(2, series: true);
    final firstSeason = fakeTitle(3, series: true);
    final c = container(
      FakeImdbRepository(
        trending: [recent, stale, firstSeason],
        seasons: {
          'tt1': [3, 4],
          'tt2': [2],
          'tt3': [1],
        },
        episodes: {
          'tt1/3': [_episode(3, 1, ago(200)), _episode(3, 2, ago(190))],
          'tt1/4': [_episode(4, 1, ago(10)), _episode(4, 2, ago(3))],
          'tt2/2': [_episode(2, 1, ago(400))],
          'tt3/1': [_episode(1, 1, ago(2))],
        },
      ),
      [
        following(recent, season: 3, episode: 2),
        following(stale, episode: 1),
        following(firstSeason, episode: 0),
      ],
    );
    await settle(c);
    // A first season is a new show, not a new season.
    expect(
      c
          .read(newReleasesProvider)
          .requireValue
          .map((r) => (r.update.series.id, r.newSeason)),
      [('tt3', false), ('tt1', true)],
    );
  });

  test(
    'season returns require the previous finale and stop once seen',
    () async {
      final series = fakeTitle(1, series: true);
      Future<List<NewRelease>> releases(
        int season,
        int episode,
        double progress,
      ) async {
        final c = container(
          FakeImdbRepository(
            trending: [series],
            seasons: {
              'tt1': [1, 3, 4],
            },
            episodes: {
              'tt1/1': [_episode(1, 1, ago(900))],
              'tt1/3': [_episode(3, 7, ago(200)), _episode(3, 8, ago(190))],
              'tt1/4': [
                _episode(4, 1, ago(20)),
                _episode(4, 7, ago(3)),
                _episode(4, 8, ago(2)),
              ],
            },
          ),
          [
            following(
              series,
              season: season,
              episode: episode,
              progress: progress,
            ),
          ],
        );
        await settle(c);
        return c.read(newReleasesProvider).requireValue;
      }

      // Monster scenario: sampling S1E1 must never promote S4E8.
      expect(await releases(1, 1, .4), isEmpty);
      expect(await releases(3, 7, 1), isEmpty);
      expect(await releases(3, 8, .4), isEmpty);
      final [returned] = await releases(3, 8, 1);
      expect(returned.newSeason, isTrue);
      expect(returned.next.number, (season: 4, episode: 1));
      // Sampling its first episode does not take it away.
      expect(await releases(4, 1, .4), hasLength(1));
      final [next] = await releases(4, 7, 1);
      expect(next.next.number.episode, 8);
      expect(await releases(4, 8, 1), isEmpty);
    },
  );

  test('new episodes are recent ones the viewer is caught up to', () async {
    final caughtUp = fakeTitle(1, series: true);
    final behind = fakeTitle(2, series: true);
    final stale = fakeTitle(3, series: true);
    final premiere = fakeTitle(4, series: true);
    final c = container(
      FakeImdbRepository(
        trending: [caughtUp, behind, stale, premiere],
        seasons: {
          'tt1': [1],
          'tt2': [1],
          'tt3': [1],
          'tt4': [1, 2],
        },
        episodes: {
          'tt1/1': [_episode(1, 4, ago(9)), _episode(1, 5, ago(3))],
          'tt2/1': [_episode(1, 4, ago(9)), _episode(1, 5, ago(3))],
          'tt3/1': [_episode(1, 2, ago(300))],
          'tt4/1': [_episode(1, 1, ago(90)), _episode(1, 2, ago(83))],
          // Episodes count from the day after their date, so none is today's.
          'tt4/2': [_episode(2, 1, ago(2))],
        },
      ),
      [
        following(caughtUp, episode: 4, progress: .9),
        following(behind, episode: 3),
        following(stale, episode: 1),
        following(premiere, episode: 2),
      ],
    );
    await settle(c);
    // One behind by two recent episodes hears of both.
    final releases = c.read(newReleasesProvider).requireValue;
    expect(releases.map((r) => (r.update.series.id, r.episodes.length)), [
      ('tt4', 1),
      ('tt1', 1),
      ('tt2', 2),
    ]);
    expect(c.read(sectionCountsProvider)[ListsSection.newEpisodes], 3);
  });

  test('a failing series is named while the others still show', () async {
    final fine = fakeTitle(1, series: true),
        broken = fakeTitle(2, series: true);
    final imdb = _FailingImdb(
      broken.id,
      seasons: {
        'tt1': [1],
      },
      episodes: {
        'tt1/1': [_episode(1, 1, ago(9)), _episode(1, 2, ago(3))],
      },
    );
    final c = container(imdb, [
      following(fine, episode: 1),
      following(broken, episode: 1),
    ]);
    await settle(c);
    expect(
      c.read(newReleasesProvider).requireValue.single.update.series.id,
      fine.id,
    );
    expect(c.read(releaseCheckProvider).failed.keys, [broken.id]);
    expect(c.read(sectionTallyProvider)[ListsSection.newEpisodes], '1+');
  });

  test('a slow series does not hold the others back', () async {
    final fine = fakeTitle(1, series: true), slow = fakeTitle(2, series: true);
    final imdb = FakeImdbRepository(
      trending: [fine, slow],
      seasons: {
        'tt1': [1],
      },
      episodes: {
        'tt1/1': [_episode(1, 1, ago(9)), _episode(1, 2, ago(3))],
      },
    );
    final c = ProviderContainer(
      overrides: [
        imdbRepositoryProvider.overrideWithValue(imdb),
        seriesUpdateProvider(slow.id)
            .overrideWith((ref) => Completer<SeriesUpdate?>().future),
        ...followedSeriesOverrides([
          following(fine, episode: 1),
          following(slow, episode: 1),
        ]),
        ...watchingOverrides([fine, slow]),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(newReleasesProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(seriesUpdateProvider(fine.id).future);
    await c.pump();
    expect(c.read(newReleasesProvider).requireValue, hasLength(1));
    expect(c.read(releaseCheckProvider).checking, 1);
  });

  test('a completed series returns with a new season unless muted', () async {
    final show = fakeTitle(1, series: true);
    Future<List<NewRelease>> releases(bool notify) async {
      final c = ProviderContainer(
        overrides: [
          imdbRepositoryProvider.overrideWithValue(
            FakeImdbRepository(
              trending: [show],
              seasons: {
                'tt1': [1, 2],
              },
              episodes: {
                'tt1/1': [_episode(1, 1, ago(400))],
                'tt1/2': [_episode(2, 1, ago(3))],
              },
            ),
          ),
          ...followedSeriesOverrides([
            following(show, episode: 1).copyWith(notify: notify),
          ]),
          ...watchListsOverrides([
            ListEntry(
              title: show,
              status: WatchStatus.completed,
              updatedAt: today,
            ),
          ]),
        ],
      );
      addTearDown(c.dispose);
      await settle(c);
      expect(c.read(trackedSeriesProvider), isEmpty, reason: 'no downloads');
      return c.read(newReleasesProvider).requireValue;
    }

    expect((await releases(true)).single.newSeason, isTrue);
    expect(await releases(false), isEmpty);
  });
}

/// Answers for every series but [failing].
class _FailingImdb extends FakeImdbRepository {
  _FailingImdb(this.failing, {super.seasons, super.episodes});
  final String failing;

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) => id == failing
      ? Future.error(StateError('offline'))
      : super.getTitleDetails(id, previewLimit: previewLimit);
}
