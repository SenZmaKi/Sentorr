import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../shared/net/cache_tiers.dart';
import '../shared/net/interceptors/request_logging.dart';
import 'client.dart';
import 'mappers.dart' as map;
import 'person_mappers.dart' as map;
import 'models.dart';
import 'queries.dart';

/// IMDb owns the unofficial schema. Sentorr owns query documents and models.
/// The supplied Dio remains caller-owned; no global singleton or browser.
class ImdbRepository {
  ImdbRepository(Dio dio, {String? endpoint})
    : _client = endpoint == null
          ? ImdbClient(dio)
          : ImdbClient(dio, endpoint: endpoint);
  final ImdbClient _client;

  void _limit(int value) {
    if (value < 1 || value > 50) throw RangeError.range(value, 1, 50, 'limit');
  }

  void _id(String value) {
    if (!RegExp(r'^tt\d+$').hasMatch(value)) {
      throw ArgumentError.value(value, 'titleId');
    }
  }

  T _parse<T>(T Function() action) {
    try {
      return action();
    } on ImdbException {
      rethrow;
    } catch (error, stack) {
      // The schema is unofficial; this names the field that moved.
      Logger('sentorr.imdb').warning('Unexpected response shape', error, stack);
      throw const ImdbException('Unexpected IMDb response shape.');
    }
  }

  map.Json _title(map.Json data, String id) {
    final title = map.object(data['title']);
    if (title == null) throw ImdbException('Title $id was not found.');
    return title;
  }

  Map<String, Object?> _pageVariables(String id, int limit, String? cursor) {
    _id(id);
    _limit(limit);
    return {'id': id, 'first': limit, 'after': ?cursor};
  }

  Future<List<ImdbTitle>> trendingTitles({
    int limit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    _limit(limit);
    final data = await _client.query(
      'SentorrTrending',
      trendingTitlesQuery,
      {'first': limit},
      cancelToken: cancelToken,
      refresh: refresh,
    );
    return _parse(() => map.titlePage(data['topMeterTitles']).items);
  }

  /// Summaries of [ids], in their order; those IMDb lacks or that cannot be
  /// watched are left out.
  Future<List<ImdbTitle>> getTitles(
    List<String> ids, {
    CancelToken? cancelToken,
  }) async {
    ids.forEach(_id);
    final found = <String, ImdbTitle>{};
    for (var start = 0; start < ids.length; start += 50) {
      final data = await _client.query('SentorrTitles', titlesQuery, {
        'ids': ids.skip(start).take(50).toList(),
      }, cancelToken: cancelToken);
      final titles = _parse(
        () => [
          for (final t in map.array(data['titles']))
            if (map.object(t) case final json?) map.title(json),
        ],
      );
      for (final t in titles) {
        if (t.isWatchable) found[t.id] = t;
      }
    }
    return [for (final id in ids) ?found[id]];
  }

  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    _limit(limit);
    final data = await _client.query(
      'SentorrSearch',
      searchTitlesQuery,
      {
        'first': limit,
        'after': ?cursor,
        'constraints': filters.constraints,
        'sort': filters.ordering,
      },
      tier: CacheTier.liveSearch,
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(
      () => map.titlePage(data['advancedTitleSearch'], nested: true),
    );
  }

  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    _id(id);
    _limit(previewLimit);
    final data = await _client.query(
      'SentorrDetails',
      titleDetailsQuery,
      {'id': id, 'first': previewLimit},
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(() => map.details(_title(data, id)));
  }

  Future<ImdbEpisode> getEpisode(
    String id, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    _id(id);
    final data = await _client.query(
      'SentorrEpisode',
      episodeQuery,
      {'id': id},
      refresh: refresh,
      cancelToken: cancelToken,
    );
    final episode = _parse(() => map.episode(_title(data, id)));
    if (episode.title.typeId != 'tvEpisode') {
      throw ImdbException('$id is not an episode.');
    }
    return episode;
  }

  Future<ImdbPage<ImdbEpisode>> getEpisodes(
    String id,
    int seasonNumber, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (seasonNumber < 0) throw RangeError.value(seasonNumber, 'seasonNumber');
    final variables = _pageVariables(id, limit, cursor)
      ..['season'] = seasonNumber.toString();
    final data = await _client.query(
      'SentorrEpisodes',
      episodesQuery,
      variables,
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(() {
      final episodes = map.object(_title(data, id)['episodes']);
      if (episodes == null) {
        throw ImdbException('$id has no episode collection.');
      }
      return map.page(episodes['episodes'], map.episode);
    });
  }

  Future<ImdbPage<ImdbReview>> getReviews(
    String id, {
    int limit = 20,
    String? cursor,
    bool hideSpoilers = true,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final variables = _pageVariables(id, limit, cursor)
      ..['filter'] = {if (hideSpoilers) 'spoiler': 'EXCLUDE'};
    final data = await _client.query(
      'SentorrReviews',
      reviewsQuery,
      variables,
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(() => map.page(_title(data, id)['reviews'], map.review));
  }

  /// The cast of [id] in billing order.
  Future<ImdbPage<ImdbCredit>> getCredits(
    String id, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final data = await _client.query(
      'SentorrCredits',
      creditsQuery,
      _pageVariables(id, limit, cursor),
      tier: CacheTier.reference,
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(() => map.page(_title(data, id)['credits'], map.credit));
  }

  Future<ImdbPage<ImdbTitle>> getRecommendations(
    String id, {
    int limit = 10,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final data = await _client.query(
      'SentorrRecommendations',
      recommendationsQuery,
      _pageVariables(id, limit, cursor),
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(() => map.titlePage(_title(data, id)['moreLikeThisTitles']));
  }

  Future<ImdbPage<ImdbImage>> getImages(
    String id, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final data = await _client.query(
      'SentorrImages',
      imagesQuery,
      _pageVariables(id, limit, cursor),
      tier: CacheTier.reference,
      refresh: refresh,
      cancelToken: cancelToken,
    );
    return _parse(
      () => map.page(_title(data, id)['images'], (j) => map.image(j)!),
    );
  }

  void _personId(String value) {
    if (!RegExp(r'^nm\d+$').hasMatch(value)) {
      throw ArgumentError.value(value, 'personId');
    }
  }

  map.Json _person(map.Json data, String id) {
    final person = map.object(data['name']);
    if (person == null) throw ImdbException('Person $id was not found.');
    return person;
  }

  /// The filmography of [id] from [cursor], where [getPerson]'s ends.
  Future<ImdbPage<ImdbFilmCredit>> getPersonCredits(
    String id, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    _personId(id);
    final data = await _client.query(
      'SentorrPersonCredits',
      personCreditsQuery,
      {
        'id': id,
        'first': 250,
        'after': ?cursor,
        'categories': personCreditCategories,
      },
      cancelToken: cancelToken,
    );
    return _parse(() => map.filmCredits(_person(data, id)['credits']));
  }

  /// The photos of [id] from [cursor], where [getPerson]'s end.
  Future<ImdbPage<ImdbImage>> getPersonImages(
    String id, {
    int limit = 50,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    _personId(id);
    _limit(limit);
    final data = await _client.query('SentorrPersonImages', personImagesQuery, {
      'id': id,
      'first': limit,
      'after': ?cursor,
    }, cancelToken: cancelToken);
    return _parse(
      () => map.page(_person(data, id)['images'], (j) => map.image(j)!),
    );
  }

  /// The latest episodes of [seriesId] person [id] worked on in
  /// [categories], newest first; the total says when there are more.
  Future<ImdbPage<ImdbEpisode>> getPersonEpisodes(
    String id,
    String seriesId,
    List<String> categories, {
    CancelToken? cancelToken,
  }) async {
    _personId(id);
    _id(seriesId);
    final data = await _client.query(
      'SentorrPersonEpisodes',
      personEpisodesQuery,
      {'id': id, 'series': seriesId, 'first': 250, 'categories': categories},
      cancelToken: cancelToken,
    );
    return _parse(() => map.creditedEpisodes(_person(data, id)['credits']));
  }

  /// A person's profile and filmography, with a first page of [photoLimit]
  /// photos. Sections IMDb fails to give are left empty and named in
  /// [ImdbPersonDetails.missing].
  Future<ImdbPersonDetails> getPerson(
    String id, {
    int photoLimit = 20,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    _personId(id);
    _limit(photoLimit);
    final failed = <String>{};
    final data = await _client.query(
      'SentorrPerson',
      personDetailsQuery,
      {'id': id, 'first': photoLimit, 'categories': personCreditCategories},
      refresh: refresh,
      cancelToken: cancelToken,
      onPartial: (paths) => failed.addAll([
        for (final p in paths)
          if (p.length > 1) '${p[1]}',
      ]),
    );
    return _parse(() => map.person(_person(data, id), failed: failed));
  }

  /// The series an episode belongs to; null when [id] is not an episode.
  Future<ImdbTitle?> getSeriesOf(String id, {CancelToken? cancelToken}) async {
    _id(id);
    final data = await _client.query(
      'SentorrEpisodeSeries',
      episodeSeriesQuery,
      {'id': id},
      cancelToken: cancelToken,
    );
    return _parse(() {
      final series = map.object(_title(data, id)['series']);
      final title = map.object(series?['series']);
      return title == null ? null : map.title(title);
    });
  }

  /// What IMDb's own search box offers for [term]. Unlike [searchTitles] it
  /// forgives spelling and knows years, native titles and IMDb ids.
  Future<ImdbSuggestions> suggest(
    String term, {
    CancelToken? cancelToken,
  }) async {
    final normalized = term.trim().toLowerCase();
    if (normalized.isEmpty) return ImdbSuggestions();
    final response = await _client.dio.get<Object?>(
      'https://v3.sg.media-imdb.com/suggestion/x/${Uri.encodeComponent(normalized)}.json',
      cancelToken: cancelToken,
      options: Options(
        extra: {
          // The path is what the viewer typed.
          privatePathKey: true,
          ...cachedRequest(
            CacheTier.liveSearch,
            isValid: (data) => ImdbClient.decodeJson(data)['d'] is List,
          ),
        },
      ),
    );
    if (response.statusCode != 200) {
      throw ImdbException('HTTP ${response.statusCode}');
    }
    final json = ImdbClient.decodeJson(response.data);
    return _parse(() => map.suggestions(json['d']));
  }
}
