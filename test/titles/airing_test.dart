import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/titles/airing.dart';

void main() {
  ImdbEpisode dated(ImdbDate? date) => ImdbEpisode(
    title: ImdbTitle(id: 'tt1', title: 'Episode'),
    releaseDate: date,
  );
  final now = DateTime.utc(2026, 6, 10, 12);
  bool upcoming(ImdbDate? date) => isUpcoming(dated(date), now: now);

  test('an episode is upcoming until its day has ended', () {
    expect(upcoming(const ImdbDate(year: 2026, month: 6, day: 9)), isFalse);
    expect(upcoming(const ImdbDate(year: 2026, month: 6, day: 10)), isTrue);
    expect(upcoming(const ImdbDate(year: 2027, month: 1, day: 1)), isTrue);
  });

  test('a partial date counts from the earliest it could be', () {
    expect(upcoming(const ImdbDate(year: 2026)), isFalse);
    expect(upcoming(const ImdbDate(year: 2026, month: 7)), isTrue);
    expect(upcoming(const ImdbDate(year: 2027)), isTrue);
  });

  test('an undated episode stays playable', () {
    expect(upcoming(null), isFalse);
  });

  group('a season', () {
    ImdbEpisode numbered(int n, [ImdbDate? date]) => ImdbEpisode(
      title: ImdbTitle(id: 'tt$n', title: 'Episode $n'),
      episodeNumber: n,
      releaseDate: date,
    );
    const past = ImdbDate(year: 2026, month: 1, day: 1);
    const future = ImdbDate(year: 2026, month: 12, day: 1);
    List<int?> aired(List<ImdbEpisode> season, {bool all = false}) => [
      for (final e in airedEpisodesOf(season, all: all, now: now))
        e.episodeNumber,
    ];

    test('counts an undated episode once a later one is out', () {
      expect(
        aired([numbered(1), numbered(2, past), numbered(3), numbered(4)]),
        [1, 2],
      );
    });

    test('counts undated ones when all of it must be out', () {
      expect(
        aired([numbered(1, past), numbered(2), numbered(3, future)], all: true),
        [1, 2],
      );
      expect(lastAiredOf([numbered(1), numbered(2)], all: true, now: now), 2);
      expect(lastAiredOf([numbered(1), numbered(2)], now: now), 0);
    });

    test('counts a partial date once the latest it could be is over', () {
      expect(aired([numbered(1, const ImdbDate(year: 2025))]), [1]);
      expect(aired([numbered(1, const ImdbDate(year: 2026, month: 6))]), []);
      expect(aired([numbered(1, const ImdbDate(year: 2026, month: 5))]), [1]);
    });
  });

  test('a title goes by its release date, else its year', () {
    final title = ImdbTitle(id: 'tt1', title: 'Movie', releaseYear: 2026);
    expect(isUpcomingTitle(title, now: now), isFalse);
    expect(
      isUpcomingTitle(
        title,
        released: const ImdbDate(year: 2026, month: 8, day: 1),
        now: now,
      ),
      isTrue,
    );
    expect(
      isUpcomingTitle(
        ImdbTitle(id: 'tt1', title: 'Movie', releaseYear: 2027),
        now: now,
      ),
      isTrue,
    );
  });
}
