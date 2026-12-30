import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../library/notifier.dart';
import '../lists/notifier.dart';
import '../shared/net/online.dart';
import '../shared/persistence/json_file_store.dart';
import '../tmdb/client.dart';
import 'models.dart';
import 'repository.dart';

/// Null in builds without a TMDB token, where nothing is grouped.
final collectionsProvider = Provider<Collections?>((ref) {
  if (tmdbReadToken.isEmpty) return null;
  final collections = Collections(
    JsonFileStore(ref.watch(appPathsProvider).collectionsFile),
    TmdbClient(ref.watch(networkClientProvider).dio),
    ref.watch(imdbRepositoryProvider),
  );
  unawaited(collections.load());
  return collections;
});

/// The collection a movie belongs to, by its IMDb id; null when none.
final movieCollectionProvider = FutureProvider.autoDispose
    .family<MovieCollection?, String>((ref, id) async {
      // Play queues read this without listening; see titleDetailsProvider.
      final keep = ref.keepAlive();
      try {
        return await ref.watch(collectionsProvider)?.of(id);
      } finally {
        keep.close();
      }
    });

/// Where the viewer's downloaded and listed movies belong, by IMDb id.
/// Watching it looks up those not known yet; they are told all at once, so
/// a page regroups once rather than film by film.
final collectionPlacesProvider =
    NotifierProvider<CollectionPlaces, Map<String, CollectionPlace>>(
      CollectionPlaces.new,
    );

class CollectionPlaces extends Notifier<Map<String, CollectionPlace>> {
  Future<void>? _running;
  bool _again = false;

  @override
  Map<String, CollectionPlace> build() {
    final collections = ref.watch(collectionsProvider);
    if (collections == null) return const {};
    void learn() => _learn(collections);
    ref
      ..listen(libraryProvider, (_, _) => learn())
      ..listen(watchListsProvider, (_, _) => learn())
      ..listen(onlineProvider, (_, online) {
        if (online) learn();
      });
    Future.microtask(learn);
    return collections.places;
  }

  void _learn(Collections collections) {
    if (!ref.mounted) return;
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _run(collections).whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        _learn(collections);
      }
    });
  }

  Future<void> _run(Collections collections) async {
    await collections.load();
    if (!ref.mounted) return;
    // What was kept shows at once, before anything is asked.
    _tell(collections);
    if (!ref.read(onlineProvider)) return;
    await collections.learn({
      for (final e in ref.read(libraryProvider))
        if (!e.item.isEpisode) e.id,
      for (final e in ref.read(watchListsProvider))
        if (e.title.canHaveEpisodes != true) e.id,
    });
    if (ref.mounted) _tell(collections);
  }

  void _tell(Collections collections) {
    final places = collections.places;
    // Nothing learned: leave what watches this alone.
    if (places.length == state.length &&
        places.entries.every((e) => identical(state[e.key], e.value))) {
      return;
    }
    state = places;
  }
}
