import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/following/latest_episode.dart';
import 'package:sentorr/following/releases.dart';
import 'package:sentorr/imdb/models.dart';

import '../support/fake_following.dart';
import '../support/fake_imdb.dart';

final _series = fakeTitle(1, series: true);

SeriesUpdate _update(
  int season,
  int episode, {
  required DateTime aired,
  ({int season, int episode})? previous,
}) => SeriesUpdate(
  series: _series,
  season: season,
  episode: ImdbEpisode(
    title: ImdbTitle(id: 'tt9$season$episode', title: 'Episode $episode'),
    seasonNumber: season,
    episodeNumber: episode,
  ),
  aired: aired,
  seasonEpisodes: 10,
  previous: previous ?? (season: season, episode: episode - 1),
);

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final lastWeek = today.subtract(const Duration(days: 7));

  test('the next episode counts once most of the one before is watched', () {
    final e5 = _update(1, 5, aired: today);
    expect(isNextFor(following(_series, episode: 4, progress: .9), e5), true);
    expect(isNextFor(following(_series, episode: 4, progress: .5), e5), false);
    expect(isNextFor(following(_series, episode: 2), e5), false);
    // Already started or past it.
    expect(isNextFor(following(_series, episode: 5, progress: .1), e5), false);
  });

  test('a season premiere follows the last episode of the season before', () {
    final premiere = _update(
      3,
      1,
      aired: today,
      previous: (season: 2, episode: 8),
    );
    expect(
      isNextFor(following(_series, season: 2, episode: 8), premiere),
      true,
    );
    expect(
      isNextFor(following(_series, season: 2, episode: 6), premiere),
      false,
    );
  });

  test('notifies only for news: aired since last watched, not told yet', () {
    final e5 = _update(1, 5, aired: today);
    final caughtUp = following(_series, episode: 4, watchedAt: lastWeek);
    expect(shouldNotify(caughtUp, e5), true);
    expect(
      shouldNotify(
        following(_series, episode: 4, watchedAt: lastWeek, notified: 'tt915'),
        e5,
      ),
      false,
    );
    // Caught up after it aired: it was already out when they finished.
    final late = following(_series, episode: 4, watchedAt: now);
    expect(shouldNotify(late, _update(1, 5, aired: yesterday)), false);
    expect(shouldNotify(late, _update(1, 5, aired: today)), true);
    // Behind: no reason to hear about the newest one.
    expect(
      shouldNotify(following(_series, episode: 4, progress: .3), e5),
      false,
    );
  });

  SeriesUpdate drop(
    int season,
    int latest, {
    required DateTime aired,
    DateTime? premiered,
    ({int season, int episode})? finale,
  }) => SeriesUpdate(
    series: _series,
    season: season,
    episode: ImdbEpisode(
      title: ImdbTitle(id: 'tt9$season$latest', title: 'Episode $latest'),
      seasonNumber: season,
      episodeNumber: latest,
    ),
    aired: aired,
    seasonEpisodes: latest,
    premiered: premiered ?? aired,
    premiere: ImdbEpisode(
      title: ImdbTitle(id: 'tt9${season}1', title: 'Episode 1'),
      seasonNumber: season,
      episodeNumber: 1,
    ),
    previousSeasonFinale: finale,
    previous: (season: season, episode: latest - 1),
  );

  test('a whole season out at once notifies who saw the season before', () {
    // Only the newest episode was checked, so a drop never looked next.
    final s2 = drop(2, 8, aired: today, finale: (season: 1, episode: 10));
    final done = following(_series, episode: 10, watchedAt: lastWeek);
    expect(shouldNotify(done, s2), true);
    expect(
      shouldNotify(following(_series, episode: 8, watchedAt: lastWeek), s2),
      false,
    );
    // Weekly episodes past the premiere are not a drop.
    expect(
      shouldNotify(
        done,
        drop(
          2,
          3,
          aired: today,
          premiered: lastWeek,
          finale: (season: 1, episode: 10),
        ),
      ),
      false,
    );
  });

  test('a premiere notifies a series followed before it aired', () {
    final before = following(_series, episode: 0, watchedAt: lastWeek);
    expect(shouldNotify(before, drop(1, 1, aired: today)), true);
    expect(shouldNotify(before, drop(1, 6, aired: today)), true);
    expect(
      shouldNotify(
        following(_series, episode: 1, progress: .2, watchedAt: lastWeek),
        drop(1, 6, aired: today),
      ),
      false,
    );
  });

  test('an air date counts once its day ends in US Pacific time', () {
    const date = ImdbDate(year: 2026, month: 12, day: 13);
    final aired = airDate(date)!;
    // Midnight of the 14th in Kiribati (UTC+14) is still the 13th in the
    // US, before the episode airs there.
    expect(aired.isAfter(DateTime.utc(2026, 12, 13, 10)), isTrue);
    // The 13th has ended in Los Angeles.
    expect(aired, DateTime.utc(2026, 12, 14, 8));
    expect(airDate(const ImdbDate(year: 2026, month: 12)), isNull);
    // Month and year ends roll over.
    expect(
      airDate(const ImdbDate(year: 2026, month: 12, day: 31)),
      DateTime.utc(2027, 1, 1, 8),
    );
  });
}
