import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../imdb/models.dart';
import '../imdb/repository.dart';
import 'models.dart';
import 'term.dart';

final _log = Logger('sentorr.search');

/// Titles and people IMDb thinks a typed name means.
typedef BestMatches = ({List<ImdbTitle> titles, List<ImdbPersonMatch> people});

const BestMatches _none = (titles: [], people: []);

/// Suggestions are a separate service: a slow one must not hold up results.
const _patience = Duration(seconds: 4);

// IMDb refuses longer names.
const _longestTerm = 100;

/// IMDb's guesses for [query]'s name that pass its filters. These forgive
/// spelling, which the search they accompany does not; without them results
/// still show, so failures only log.
Future<BestMatches> findBestMatches(
  ImdbRepository imdb,
  SearchQuery query,
  CancelToken cancel,
) async {
  final term = query.searched;
  if (term.isEmpty || term.length > _longestTerm) return _none;
  try {
    return await _find(imdb, query, cancel).timeout(_patience);
  } catch (error) {
    if (!cancel.isCancelled) {
      // Not the error's text, which can hold what was typed.
      final reason = error is DioException
          ? error.response?.statusCode ?? error.type.name
          : error.runtimeType;
      _log.info('No best matches for this search: $reason');
    }
    return _none;
  }
}

Future<BestMatches> _find(
  ImdbRepository imdb,
  SearchQuery query,
  CancelToken cancel,
) async {
  final term = query.searched;
  final found = await imdb.suggest(term, cancelToken: cancel);
  // The details cards and filters need.
  final titles = found.titles.isEmpty
      ? const <ImdbTitle>[]
      : await imdb.getTitles([
          for (final t in found.titles) t.id,
        ], cancelToken: cancel);
  // An episode has no page of its own.
  final linked = imdbIdIn(query.term);
  final series = linked != null && titles.any((t) => t.typeId == 'tvEpisode')
      ? await imdb.getSeriesOf(linked, cancelToken: cancel)
      : null;
  return (
    titles: _exactFirst([...titles, ?series].where(query.admits), term),
    people: _likely(found, term),
  );
}

final _marks = RegExp(r'[^\p{L}\p{N}]', unicode: true);
String _plain(String name) => name.toLowerCase().replaceAll(_marks, '');

/// Titles that are the name itself, whatever its punctuation, then the rest.
List<ImdbTitle> _exactFirst(Iterable<ImdbTitle> titles, String term) {
  final name = _plain(term);
  bool exact(ImdbTitle t) => _plain(t.title) == name;
  return [...titles.where(exact), ...titles.whereNot(exact)];
}

/// People only when IMDb ranks one above every title: otherwise a common
/// word would put actors above the movie it names.
List<ImdbPersonMatch> _likely(ImdbSuggestions found, String term) {
  if (found.leadingPeople == 0) return const [];
  final words = term.toLowerCase().split(RegExp(r'\s+'));
  return [
    for (final (i, match) in found.people.indexed)
      if (i < found.leadingPeople ||
          words.every(match.person.name.toLowerCase().contains))
        match,
  ];
}
