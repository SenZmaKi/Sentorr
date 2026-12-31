import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/search/models.dart';
import 'package:sentorr/search/notifier.dart';
import 'package:sentorr/search/term.dart';

import '../support/fake_imdb.dart';

ImdbTitle _title(int n, {String typeId = 'movie', String? genre}) =>
    ImdbTitle(id: 'tt$n', title: 'Title $n', typeId: typeId, genres: [?genre]);

/// Finds [exact] by words and [suggested] by name.
class _Imdb extends FakeImdbRepository {
  _Imdb({
    this.exact = const [],
    this.suggested = const [],
    this.people = const [],
    this.leadingPeople = 0,
    this.suggestFails = false,
  });

  final List<ImdbTitle> exact, suggested;
  final List<String> people;
  final int leadingPeople;
  final bool suggestFails;
  ImdbSearchFilters? asked;

  @override
  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    asked = filters;
    return ImdbPage(items: exact, total: exact.length);
  }

  @override
  Future<ImdbSuggestions> suggest(
    String term, {
    CancelToken? cancelToken,
  }) async {
    if (suggestFails) throw const ImdbException('down');
    return ImdbSuggestions(
      titles: suggested,
      people: [
        for (final (i, name) in people.indexed)
          ImdbPersonMatch(ImdbPerson(id: 'nm$i', name: name)),
      ],
      leadingPeople: leadingPeople,
    );
  }

  @override
  Future<List<ImdbTitle>> getTitles(
    List<String> ids, {
    CancelToken? cancelToken,
  }) async => [for (final id in ids) ...suggested.where((t) => t.id == id)];

  @override
  Future<ImdbTitle?> getSeriesOf(String id, {CancelToken? cancelToken}) async =>
      _title(900, typeId: 'tvSeries');
}

Future<SearchResults> _search(_Imdb imdb, SearchQuery query) async {
  final container = ProviderContainer(
    overrides: [imdbRepositoryProvider.overrideWithValue(imdb)],
  );
  addTearDown(container.dispose);
  container.listen(searchProvider, (_, _) {});
  container.read(searchProvider.notifier).update((_) => query);
  await Future<void>.delayed(const Duration(milliseconds: 10));
  return container.read(searchProvider).results;
}

List<String> _ids(SearchResults r) => [for (final t in r.items) t.id];

void main() {
  test('best matches lead the titles that have the words', () async {
    final r = await _search(
      _Imdb(exact: [_title(1), _title(2)], suggested: [_title(2), _title(3)]),
      const SearchQuery(term: 'it'),
    );
    expect(_ids(r), ['tt2', 'tt3', 'tt1']);
    expect(r.total, 3);
    expect(r.closest, isFalse);
  });

  test('the name itself comes first, whatever its punctuation', () async {
    ImdbTitle named(int n, String name) =>
        ImdbTitle(id: 'tt$n', title: name, typeId: 'movie');
    final r = await _search(
      _Imdb(suggested: [named(1, 'Wall Street'), named(2, 'WALL·E')]),
      const SearchQuery(term: 'wall-e'),
    );
    expect(_ids(r), ['tt2', 'tt1']);
  });

  test('a misspelt name shows its closest matches', () async {
    final r = await _search(
      _Imdb(suggested: [_title(1)]),
      const SearchQuery(term: 'intersteller'),
    );
    expect(_ids(r), ['tt1']);
    expect(r.closest, isTrue);
  });

  test('best matches do not break another order', () async {
    final r = await _search(
      _Imdb(exact: [_title(1)], suggested: [_title(2)]),
      const SearchQuery(term: 'it', sort: ImdbSort.rating, descending: true),
    );
    expect(_ids(r), ['tt1']);
  });

  test('best matches pass the filters', () async {
    final r = await _search(
      _Imdb(
        suggested: [
          _title(1, genre: 'Drama'),
          _title(2, genre: 'War'),
          _title(3, genre: 'Drama', typeId: 'video'),
        ],
      ),
      const SearchQuery(term: 'it', genres: {'Drama'}),
    );
    expect(_ids(r), ['tt1']);
  });

  test('results show without best matches', () async {
    final r = await _search(
      _Imdb(exact: [_title(1)], suggestFails: true),
      const SearchQuery(term: 'it'),
    );
    expect(_ids(r), ['tt1']);
    expect(r.error, isNull);
  });

  test('people show only when one outranks every title', () async {
    Future<List<String>> people(int leading) async {
      final r = await _search(
        _Imdb(
          exact: [_title(1)],
          people: ['Brad Pitt', 'Angelina Jolie', 'Michael Pitt'],
          leadingPeople: leading,
        ),
        const SearchQuery(term: 'pitt'),
      );
      return [for (final p in r.people) p.person.name];
    }

    expect(await people(1), ['Brad Pitt', 'Michael Pitt']);
    expect(await people(0), isEmpty);
  });

  test('a link to an episode finds its series', () async {
    final r = await _search(
      _Imdb(suggested: [_title(959621, typeId: 'tvEpisode')]),
      const SearchQuery(term: 'https://www.imdb.com/title/tt959621/?ref_=x'),
    );
    expect(_ids(r), ['tt900']);
    expect(r.closest, isFalse);
  });

  test('a name searches every type, browsing only the usual ones', () {
    expect(
      const SearchQuery(term: 'piper').toFilters().typeIds,
      containsAll(['movie', 'short', 'tvMovie', 'tvSpecial']),
    );
    expect(const SearchQuery().toFilters().typeIds, isNot(contains('short')));
  });

  test('browsing by rating needs votes, searching a name does not', () {
    const browse = SearchQuery(sort: ImdbSort.rating, descending: true);
    expect(browse.toFilters().voteCount?.min, SearchQuery.ratedVotes);
    expect(browse.copyWith(term: 'dune').toFilters().voteCount, isNull);
  });

  test('terms drop what no title contains', () {
    for (final (typed, asked) in [
      (' the bear season 2 ', 'the bear'),
      ('Breaking Bad S01E02', 'Breaking Bad'),
      ('breaking bad season 1 episode 2', 'breaking bad'),
      ('https://m.imdb.com/title/tt0816692/', 'tt0816692'),
      ('https://www.imdb.com/es/name/nm0634240', 'nm0634240'),
      ('TT0816692', 'tt0816692'),
      ('season 2', 'season 2'),
      ('blade runner 2049', 'blade runner 2049'),
      ('open season', 'open season'),
    ]) {
      expect(searchTermOf(typed), asked);
    }
  });
}
