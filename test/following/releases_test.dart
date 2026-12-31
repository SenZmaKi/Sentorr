import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/following/latest_episode.dart';
import 'package:sentorr/following/marking.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/releases.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';

import '../support/fake_following.dart';
import '../support/fake_imdb.dart';

final _series = fakeTitle(1, series: true);

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);

  /// [days] says how long ago each `(season, episode)` aired, in order.
  SeriesUpdate update(Map<(int, int), int> days) {
    final released = [
      for (final MapEntry(key: (season, n), :value) in days.entries)
        ReleasedEpisode(
          (season: season, episode: n),
          ImdbEpisode(
            title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $n'),
            seasonNumber: season,
            episodeNumber: n,
          ),
          ago(value),
        ),
    ];
    final last = released.last;
    final season = last.number.season;
    return SeriesUpdate(
      series: _series,
      season: season,
      episode: last.episode,
      aired: last.aired,
      premiered: released
          .where((e) => e.number == (season: season, episode: 1))
          .firstOrNull
          ?.aired,
      seasonEpisodes: 10,
      released: released,
    );
  }

  List<int>? news(FollowedSeries followed, SeriesUpdate u) =>
      newsFor(followed, u)?.episodes.map((e) => e.number.episode).toList();
  List<int>? fresh(FollowedSeries followed, SeriesUpdate u) => newReleaseFor(
    followed,
    u,
  )?.episodes.map((e) => e.number.episode).toList();

  test('notifies only for news: aired since last watched, not told yet', () {
    final e5 = update({(1, 4): 7, (1, 5): 0});
    expect(news(following(_series, episode: 4, watchedAt: ago(6)), e5), [5]);
    expect(
      news(
        following(_series, episode: 4, watchedAt: ago(6), notified: 'tt915'),
        e5,
      ),
      isNull,
    );
    // Caught up after it aired: it was already out when they finished.
    final late = following(_series, episode: 4, watchedAt: now);
    expect(news(late, update({(1, 4): 7, (1, 5): 1})), isNull);
    expect(news(late, e5), [5]);
    // Behind, or already watching it: no reason to hear about it.
    expect(news(following(_series, episode: 4, progress: .3), e5), isNull);
    expect(news(following(_series, episode: 2, watchedAt: now), e5), isNull);
    expect(news(following(_series, episode: 5, progress: .1), e5), isNull);
  });

  test('missing several weekly episodes keeps them all as news', () {
    final u = update({(2, 3): 16, (2, 4): 9, (2, 5): 2});
    final away = following(_series, season: 2, episode: 3, watchedAt: ago(14));
    expect(news(away, u), [4, 5]);
    expect(fresh(away, u), [4, 5]);
    // Away far longer than an episode counts as recent.
    final long = update({(2, 3): 90, (2, 4): 80, (2, 5): 2});
    final since = following(_series, season: 2, episode: 3, watchedAt: ago(88));
    expect(fresh(since, long), [4, 5]);
    // Someone slowly working through it was never caught up.
    expect(
      fresh(following(_series, season: 2, episode: 3, watchedAt: now), long),
      isNull,
    );
  });

  test('a missed finale and the new season after it both count', () {
    final u = update({(1, 9): 30, (1, 10): 23, (2, 1): 3});
    final r = newReleaseFor(
      following(_series, episode: 9, watchedAt: ago(28)),
      u,
    )!;
    expect(r.next.number, (season: 1, episode: 10));
    expect(r.newSeason, isFalse);
  });

  test('a whole season out at once notifies who saw the season before', () {
    final s2 = update({(1, 10): 300, for (var n = 1; n <= 8; n++) (2, n): 0});
    final r = newsFor(following(_series, episode: 10, watchedAt: ago(7)), s2)!;
    expect(r.seasonDrop, isTrue);
    expect(r.newSeason, isTrue);
    expect(r.episodes, hasLength(8));
    expect(news(following(_series, episode: 8, watchedAt: ago(7)), s2), isNull);
  });

  test('a series followed before it began counts its premiere and on', () {
    final before = followedOnly(_series, episode: 0, at: ago(20));
    final premiere = update({(1, 1): 7});
    expect(news(before, premiere), [1]);
    expect(fresh(before, premiere), [1]);
    final second = update({(1, 1): 7, (1, 2): 0});
    expect(news(before, second), [1, 2]);
    expect(fresh(before, second), [1, 2]);
  });

  test('a baseline still marks what is new once older episodes play', () {
    final u = update({(2, 9): 8, (2, 10): 1});
    final s = followedOnly(_series, season: 2, episode: 9, at: ago(5));
    expect(news(s, u), [10]);
    final first = PlaybackItem(
      title: fakeTitle(11),
      series: _series,
      season: 1,
      episode: 1,
    );
    final started = played(
      s,
      first,
      const Duration(hours: 1),
      1,
      now,
      () => 1,
    )!;
    expect(started.watchedItem(first), isTrue);
    expect(started.watched('x', season: 2, episode: 9), isFalse);
    expect(news(started, u), [10]);
  });

  test('a release stays while it is only partly watched', () {
    final u = update({(1, 4): 9, (1, 5): 2});
    expect(fresh(following(_series, episode: 5, progress: .4), u), [5]);
    expect(fresh(following(_series, episode: 5), u), isNull);
  });

  test('a series that ended last month still has news in January', () {
    final ended = following(
      ImdbTitle(id: 'tt1', title: 'Ended', endYear: 2025),
      episode: 1,
    );
    expect(mayHaveNews(ended, now: DateTime(2026, 1, 5)), isTrue);
    expect(mayHaveNews(ended, now: DateTime(2026, 6, 5)), isFalse);
    expect(mayHaveNews(following(_series, episode: 1), now: today), isTrue);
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
