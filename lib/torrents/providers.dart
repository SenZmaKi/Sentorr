import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../settings/notifier.dart';
import '../shared/source_directory/repository.dart';
import 'models.dart';
import 'anime/adapter.dart';
import 'metadata_fetcher.dart';
import 'sources/pirate_bay.dart';
import 'sources/yts.dart';
import 'sources/bitsearch.dart';
import 'sources/nyaa.dart';
import 'filters.dart';
import 'repository.dart';
import 'resolver.dart';
import 'seeder_check.dart';

final torrentMetadataProvider = Provider<TorrentMetadataFetcher>(
  (ref) => TorrentMetadataFetcher(ref.watch(networkClientProvider).dio),
);

/// Tracker lookups go out directly, so they stop whenever torrent traffic is
/// meant to leave another way.
final seederCheckProvider = Provider<SeederCheck>(
  (ref) => SeederCheck(
    allowed: () {
      final network = ref.read(settingsProvider).network;
      return !network.routeUnreadable &&
          !network.proxy.enabled &&
          network.networkInterface == null;
    },
  ),
);

final torrentRepositoryProvider = Provider<TorrentRepository>((ref) {
  final dio = ref.watch(networkClientProvider).dio;
  ref.watch(sourceDirectoryProvider);
  final directory = ref.read(sourceDirectoryProvider.notifier);
  return TorrentRepository(
    [
      PirateBaySource(
        dio,
        endpointResolver: () =>
            directory.endpointFor(TorrentSourceId.pirateBay),
      ),
      YtsSource(
        dio,
        endpointResolver: () => directory.endpointFor(TorrentSourceId.yts),
      ),
      BitsearchSource(
        dio,
        endpointResolver: () =>
            directory.endpointFor(TorrentSourceId.bitsearch),
      ),
      NyaaSource(
        dio,
        animeAdapter: AnimeTorrentAdapter(ref.watch(imdbRepositoryProvider)),
        endpointResolver: () => directory.endpointFor(TorrentSourceId.nyaa),
      ),
    ],
    beforeSearch: ref.read(sourceDirectoryProvider.notifier).waitForRefresh,
    seederCheck: ref.watch(seederCheckProvider),
  );
});

/// Resolves against the sources the viewer has left enabled.
final torrentResolverProvider = Provider<TorrentResolver>((ref) {
  final repository = ref.watch(torrentRepositoryProvider);
  final sources = ref.watch(settingsProvider.select((s) => s.sources));
  return TorrentResolver(repository.only(sources.enabled));
});

/// The viewer's picker filters, kept for the session so the launch dialog
/// and the player's picker narrow the same way.
final torrentFiltersProvider =
    NotifierProvider<TorrentFiltersNotifier, TorrentFilters>(
      TorrentFiltersNotifier.new,
    );

class TorrentFiltersNotifier extends Notifier<TorrentFilters> {
  @override
  TorrentFilters build() => const TorrentFilters();

  void set(TorrentFilters filters) => state = filters;
}
