import 'package:flutter_riverpod/misc.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/collections/providers.dart';

/// Places already known; nothing is looked up.
class _Places extends CollectionPlaces {
  _Places(this._places);
  final Map<String, CollectionPlace> _places;

  @override
  Map<String, CollectionPlace> build() => _places;
}

/// Puts [released], dates by IMDb id, in one collection.
Override collectionPlaces(Map<String, String> released) =>
    collectionPlacesProvider.overrideWith(
      () => _Places({
        for (final MapEntry(:key, :value) in released.entries)
          key: CollectionPlace(id: 295, name: 'Pirates', released: value),
      }),
    );
