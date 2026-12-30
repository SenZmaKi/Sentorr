import '../imdb/models.dart';

/// Where a movie sits among the films made to follow one another, e.g.
/// *Dead Man's Chest* in the Pirates of the Caribbean Collection.
class CollectionPlace {
  const CollectionPlace({required this.id, required this.name, this.released});

  /// TMDB's id for the collection.
  final int id;
  final String name;

  /// `YYYY-MM-DD`; null until a date is announced.
  final String? released;

  bool releasedBy(DateTime now) {
    final date = DateTime.tryParse(released ?? '');
    return date != null && !date.isAfter(now);
  }

  /// Release order, undated films last.
  static int compare(CollectionPlace a, CollectionPlace b) =>
      (a.released ?? '9999').compareTo(b.released ?? '9999');
}

/// A collection's movies in release order, announced ones included.
class MovieCollection {
  MovieCollection({
    required this.id,
    required this.name,
    required List<ImdbTitle> titles,
    required Set<String> released,
  }) : titles = List.unmodifiable(titles),
       released = Set.unmodifiable(released);

  final int id;
  final String name;
  final List<ImdbTitle> titles;

  /// IMDb ids of the movies already out: what can be played or downloaded.
  final Set<String> released;

  List<ImdbTitle> get out => [
    for (final t in titles)
      if (released.contains(t.id)) t,
  ];

  /// Movies already out that follow [titleId].
  List<ImdbTitle> after(String titleId) {
    final at = titles.indexWhere((t) => t.id == titleId);
    if (at < 0) return const [];
    return [
      for (final t in titles.skip(at + 1))
        if (released.contains(t.id)) t,
    ];
  }
}

/// Items of one collection, in release order.
typedef CollectionGroup<T> = ({int id, String name, List<T> items});

/// Splits [items] into collections, wherever two or more share one, and the
/// rest. Both keep the order the items first appear in. [idOf] is null for
/// what is not a movie.
({List<CollectionGroup<T>> groups, List<T> rest}) groupByCollection<T>(
  Iterable<T> items,
  String? Function(T item) idOf,
  Map<String, CollectionPlace> places,
) {
  final byId = <int, List<T>>{};
  for (final item in items) {
    if (places[idOf(item)] case final place?) {
      byId.putIfAbsent(place.id, () => []).add(item);
    }
  }
  byId.removeWhere((_, films) => films.length < 2);
  return (
    groups: [
      for (final MapEntry(key: id, value: films) in byId.entries)
        (
          id: id,
          name: places[idOf(films.first)]!.name,
          items: films
            ..sort(
              (a, b) =>
                  CollectionPlace.compare(places[idOf(a)]!, places[idOf(b)]!),
            ),
        ),
    ],
    rest: [
      for (final item in items)
        if (!byId.containsKey(places[idOf(item)]?.id)) item,
    ],
  );
}
