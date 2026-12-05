import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/discord/activity.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';

void main() {
  final series = ImdbTitle(
    id: 'tt11280740',
    title: 'Severance',
    poster: const ImdbImage(
      url: 'https://m.media-amazon.com/images/M/a._V1_.jpg',
    ),
  );
  final episode = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Half Loop'),
    series: series,
    season: 1,
    episode: 2,
  );

  test('a playing episode shows its show, episode and progress', () {
    final start = DateTime.utc(2026, 12, 4, 20);
    final activity = discordActivity(
      episode,
      startedAt: start,
      duration: const Duration(minutes: 50),
    );
    expect(activity['type'], 3);
    expect(activity['details'], 'Severance');
    expect(activity['state'], 'S1E2 · Half Loop');
    expect(activity['timestamps'], {
      'start': start.millisecondsSinceEpoch,
      'end': start.add(const Duration(minutes: 50)).millisecondsSinceEpoch,
    });
    expect((activity['assets'] as Map)['large_image'], contains('UX360'));
    expect(activity['buttons'], [
      {
        'label': 'View on IMDb',
        'url': 'https://www.imdb.com/title/tt11280740/',
      },
      {'label': 'Get Sentorr', 'url': 'https://senzmaki.github.io/Sentorr/'},
    ]);
  });

  test('paused playback shows no progress bar', () {
    final activity = discordActivity(
      episode,
      duration: const Duration(hours: 1),
    );
    expect(activity['state'], 'S1E2 · Paused');
    expect(activity.containsKey('timestamps'), isFalse);
  });

  test('a movie shows its year and short titles are padded', () {
    final movie = PlaybackItem(
      title: ImdbTitle(id: 'tt2', title: 'M', releaseYear: 1931),
    );
    final activity = discordActivity(movie, startedAt: DateTime.now());
    expect(activity['state'], '1931');
    expect((activity['details'] as String).length, 2);
    expect(activity.containsKey('timestamps'), isFalse);
  });
}
