import 'dart:async';

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../imdb/repository.dart';
import '../shared/persistence/json_file_store.dart';
import '../tmdb/client.dart';
import 'models.dart';
import 'snapshot.dart';

final _log = Logger('sentorr.collections');

/// Movie collections: TMDB says which films belong together, IMDb describes
/// them. What TMDB says is kept, so it is asked once a month at most and
/// films stay grouped offline.
class Collections {
  Collections(this._store, this._tmdb, this._imdb, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Sequels are announced now and then, so what is known is asked again.
  static const freshFor = Duration(days: 30);

  /// Lookups in flight together.
  static const _parallel = 4;

  final JsonFileStore _store;
  final TmdbClient _tmdb;
  final ImdbRepository _imdb;
  final DateTime Function() _now;

  Future<void>? _loading;
  CollectionsSnapshot _snapshot = const CollectionsSnapshot();
  final _asking = <String, Future<CheckedPlace?>>{};

  /// Every placed movie known so far, by IMDb id; empty until loaded.
  Map<String, CollectionPlace> get places => _snapshot.places;

  /// Reads what was kept, once.
  Future<void> load() => _loading ??= () async {
    try {
      _snapshot = CollectionsSnapshot.fromJson(await _store.read());
    } catch (error) {
      _log.info('Saved collections could not be read ($error)');
    }
  }();

  /// The collection [imdbId] belongs to, with every film in it; null when it
  /// stands alone or TMDB cannot be reached. Throws when IMDb cannot
  /// describe the films.
  Future<MovieCollection?> of(String imdbId) async {
    await load();
    final place = (await _placeOf(imdbId))?.place;
    if (place == null) return null;
    final ids = await _filmsOf(place);
    if (ids.length < 2) return null;
    final titles = await _imdb.getTitles(ids);
    if (titles.length < 2 || !titles.any((t) => t.id == imdbId)) return null;
    final now = _now();
    final places = this.places;
    return MovieCollection(
      id: place.id,
      name: place.name,
      titles: titles,
      released: {
        for (final t in titles)
          if (places[t.id]?.releasedBy(now) ?? false) t.id,
      },
    );
  }

  /// Learns where each of [imdbIds] belongs. Stops at the first outage;
  /// false when any is still unknown.
  Future<bool> learn(Iterable<String> imdbIds) async {
    await load();
    final waiting = [
      for (final id in imdbIds)
        if (!_fresh(_snapshot.movies[id]?.checked)) id,
    ];
    if (waiting.isEmpty) return true;
    _log.info('Checking ${waiting.length} movies for collections');
    var next = 0;
    var reached = true;
    Future<void> work() async {
      while (reached && next < waiting.length) {
        if (await _placeOf(waiting[next++]) case final checked?
            when _fresh(checked.checked)) {
          continue;
        }
        reached = false;
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) work()]);
    return reached;
  }

  bool _fresh(DateTime? checked) =>
      checked != null && _now().difference(checked) < freshFor;

  /// What is known of [imdbId], asking TMDB when that is old; the old answer
  /// stands in when it cannot be reached, null when there is none.
  Future<CheckedPlace?> _placeOf(String imdbId) {
    final known = _snapshot.movies[imdbId];
    if (_fresh(known?.checked)) return Future.value(known);
    // A block, so the future removed is not returned and awaited by itself.
    return _asking[imdbId] ??= _ask(imdbId, known).whenComplete(() {
      _asking.remove(imdbId);
    });
  }

  Future<CheckedPlace?> _ask(String imdbId, CheckedPlace? known) async {
    try {
      final movie = await _tmdb.movie(imdbId);
      final checked = (place: _place(movie), checked: _now());
      _keep(movies: {imdbId: checked});
      return checked;
    } on DioException catch (error) {
      _log.info('Collection lookup for $imdbId failed (${_reason(error)})');
      return known;
    }
  }

  /// The IMDb ids of the collection's films, in release order.
  Future<List<String>> _filmsOf(CollectionPlace collection) async {
    final id = collection.id;
    if (_fresh(_snapshot.listed[id])) return _snapshot.filmsOf(id);
    try {
      final parts = await _tmdb.collection(id) ?? const <int>[];
      final movies = <String, CheckedPlace>{};
      for (var i = 0; i < parts.length; i += _parallel) {
        final read = await Future.wait([
          for (final part in parts.skip(i).take(_parallel))
            _tmdb.movie('$part'),
        ]);
        for (final movie in read) {
          // Films announced without an IMDb page cannot be opened.
          if (movie?.imdbId case final imdbId?) {
            movies[imdbId] = (place: _place(movie), checked: _now());
          }
        }
      }
      _keep(movies: movies, listed: {id: _now()});
    } on DioException catch (error) {
      _log.info(
        'Films of ${collection.name} could not be read (${_reason(error)}); '
        'using the ${_snapshot.filmsOf(id).length} known',
      );
    }
    return _snapshot.filmsOf(id);
  }

  static CollectionPlace? _place(TmdbMovie? movie) => switch (movie) {
    (
      imdbId: _,
      :final released,
      collectionId: final id?,
      collectionName: final name?,
    ) =>
      CollectionPlace(id: id, name: name, released: released),
    _ => null,
  };

  static Object _reason(DioException error) =>
      error.response?.statusCode ?? error.type.name;

  void _keep({
    Map<String, CheckedPlace> movies = const {},
    Map<int, DateTime> listed = const {},
  }) {
    _snapshot = CollectionsSnapshot(
      movies: {..._snapshot.movies, ...movies},
      listed: {..._snapshot.listed, ...listed},
    );
    // The store logs a failed save; losing this only costs asking again.
    _store.write(_snapshot.toJson()).ignore();
  }

  /// Completes once what was learned is on disk.
  Future<void> get saved => _store.flushed;
}
