import 'models.dart';

/// What TMDB said of one movie: its [place], or null when it stands alone.
typedef CheckedPlace = ({CollectionPlace? place, DateTime checked});

/// Everything learned about collections, as saved. Only a cache: anything
/// unreadable is asked for again.
class CollectionsSnapshot {
  const CollectionsSnapshot({this.movies = const {}, this.listed = const {}});

  /// By IMDb id.
  final Map<String, CheckedPlace> movies;

  /// When each collection's full list of movies was last read, by its id.
  /// Its movies are those in [movies] placed in it.
  final Map<int, DateTime> listed;

  /// The movies placed in a collection.
  Map<String, CollectionPlace> get places => {
    for (final MapEntry(:key, :value) in movies.entries) key: ?value.place,
  };

  /// The IMDb ids of [collection]'s known movies, in release order.
  List<String> filmsOf(int collection) {
    final films = [
      for (final MapEntry(:key, :value) in places.entries)
        if (value.id == collection) (key, value),
    ]..sort((a, b) => CollectionPlace.compare(a.$2, b.$2));
    return [for (final (id, _) in films) id];
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'movies': {
      for (final MapEntry(key: id, value: m) in movies.entries)
        id: {
          'checked': m.checked.toUtc().toIso8601String(),
          if (m.place case final place?) ...{
            'collection': place.id,
            'name': place.name,
            'released': ?place.released,
          },
        },
    },
    'listed': {
      for (final MapEntry(:key, :value) in listed.entries)
        '$key': value.toUtc().toIso8601String(),
    },
  };

  static final _imdb = RegExp(r'^tt\d{1,12}$');

  static CollectionsSnapshot fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const CollectionsSnapshot();
    final movies = json['movies'], listed = json['listed'];
    return CollectionsSnapshot(
      movies: {
        if (movies is Map<String, dynamic>)
          for (final MapEntry(key: id, :value) in movies.entries)
            if (_imdb.hasMatch(id)) id: ?_checked(value),
      },
      listed: {
        if (listed is Map<String, dynamic>)
          for (final MapEntry(:key, :value) in listed.entries)
            if ((int.tryParse(key), _date(value)) case (final id?, final at?))
              id: at,
      },
    );
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  static CheckedPlace? _checked(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final checked = _date(json['checked']);
    if (checked == null) return null;
    return (
      checked: checked,
      place: switch (json) {
        {'collection': final int id, 'name': final String name} =>
          CollectionPlace(
            id: id,
            name: name,
            released: json['released'] is String
                ? json['released'] as String
                : null,
          ),
        _ => null,
      },
    );
  }
}
