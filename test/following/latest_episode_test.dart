import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/following/due_episodes.dart';
import 'package:sentorr/following/latest_episode.dart';
import 'package:sentorr/following/releases.dart';
import 'package:sentorr/imdb/models.dart';

import '../support/fake_following.dart';
import '../support/fake_imdb.dart';

void main() {
  test('news and Continue agree on an episode IMDb does not date', () async {
    final show = fakeTitle(2, series: true);
    final today = DateTime.now();
    ImdbEpisode episode(int n, {int? daysAgo}) {
      final day = daysAgo == null
          ? null
          : today.subtract(Duration(days: daysAgo));
      return ImdbEpisode(
        title: ImdbTitle(id: 'tt9$n', title: 'Episode $n'),
        seasonNumber: 1,
        episodeNumber: n,
        releaseDate: day == null
            ? null
            : ImdbDate(year: day.year, month: day.month, day: day.day),
      );
    }

    final imdb = FakeImdbRepository(
      seasons: {
        show.id: [1],
      },
      episodes: {
        '${show.id}/1': [
          episode(1, daysAgo: 20),
          episode(2),
          episode(3, daysAgo: 6),
          // Not known to be out: nothing after it is.
          episode(4),
        ],
      },
    );
    final followed = following(
      show,
      episode: 1,
      watchedAt: today.subtract(const Duration(days: 10)),
    );
    final update = (await latestEpisode(imdb, show.id))!;
    final news = newReleaseFor(followed, update)!;
    final due = await dueEpisodes(imdb, followed);
    expect([for (final e in news.episodes) e.number.episode], [2, 3]);
    expect([for (final item in due) item.episode], [2, 3]);
    expect(news.next.aired, news.episodes.last.aired);
  });
}
