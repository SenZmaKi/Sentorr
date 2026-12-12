import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/home/series_updates.dart';
import 'package:sentorr/imdb/models.dart';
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
    final [update] = await c.read(seriesUpdatesProvider.future);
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
    await c.read(seriesUpdatesProvider.future);
    // A first season is a new show, not a new season.
    final seasons = c.read(newSeasonsProvider).requireValue;
    expect(seasons.map((u) => (u.series.id, u.season)), [('tt1', 4)]);
    expect(c.read(newEpisodesProvider).requireValue, isEmpty);
    expect(
      c.read(newSeriesReleasesProvider).requireValue.map((u) => u.series.id),
      ['tt1'],
    );
  });

  test(
    'season returns require the previous finale and stop once started',
    () async {
      final series = fakeTitle(1, series: true);
      Future<List<SeriesUpdate>> releases(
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
        await c.read(seriesUpdatesProvider.future);
        return c.read(newSeriesReleasesProvider).requireValue;
      }

      // Monster scenario: sampling S1E1 must never promote S4E8.
      expect(await releases(1, 1, .4), isEmpty);
      expect(await releases(3, 7, 1), isEmpty);
      expect(await releases(3, 8, .4), isEmpty);
      final [returned] = await releases(3, 8, 1);
      expect(returned.season, 4);
      expect(returned.premiere!.episodeNumber, 1);
      expect(await releases(4, 1, .4), isEmpty);
      final [next] = await releases(4, 7, 1);
      expect(next.episode.episodeNumber, 8);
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
    await c.read(seriesUpdatesProvider.future);
    final episodes = c.read(newEpisodesProvider).requireValue;
    expect(episodes.map((u) => u.series.id), ['tt4', 'tt1']);
    // Four tracked shows, but only two have a new episode for the viewer.
    expect(c.read(sectionCountsProvider)[ListsSection.newEpisodes], 2);
    final combined = c.read(newSeriesReleasesProvider).requireValue;
    expect(combined.map((u) => u.series.id), ['tt4', 'tt1']);
    expect(combined.where((u) => u.series.id == 'tt4'), hasLength(1));
  });
}
