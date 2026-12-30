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
}
