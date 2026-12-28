import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../imdb/images.dart';
import '../imdb/models.dart';
import '../imdb/providers.dart';
import '../settings/notifier.dart';
import '../settings/skip_settings.dart';
import '../shared/net/online.dart';
import '../skip/introdb.dart';
import '../skip/theintrodb.dart';
import '../titles/episodes.dart';
import 'notifier.dart';

final _log = Logger('sentorr.offline');

/// Artwork widths kept on disk for downloads: washes and cards, then heroes.
/// Offline, artwork shows whichever size is nearest.
const _artworkWidths = [360, 1080];

/// While online, keeps what downloaded titles need offline in the caches:
/// their details, artwork, episode lists and community skip timestamps.
/// Bootstrap reads it once; it follows the library from then on.
final offlineWarmupProvider = Provider<void>((ref) {
  final warmed = <String>{};
  final warmedSegments = <(String, SkipSource)>{};
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  var running = false, again = false;

  Future<void> warmSegments() async {
    for (final entry in ref.read(libraryProvider)) {
      if (!ref.mounted || !ref.read(onlineProvider)) return;
      final settings = ref.read(settingsProvider).skip;
      final item = entry.item;
      for (final source in [SkipSource.introDb, SkipSource.theIntroDb]) {
        if (!ref.mounted || !ref.read(onlineProvider)) return;
        final key = (item.id, source);
        if (!settings.enabled(source) || warmedSegments.contains(key)) continue;
        try {
          switch (source) {
            case SkipSource.introDb:
              await ref
                  .read(introDbProvider)
                  .segmentsFor(item, cancelToken: cancel);
            case SkipSource.theIntroDb:
              await ref
                  .read(theIntroDbProvider)
                  ?.segmentsFor(item, cancelToken: cancel);
            default:
              break;
          }
          warmedSegments.add(key);
        } on Object catch (error) {
          if (!cancel.isCancelled) {
            _log.info('Could not warm ${source.name} for $item', error);
          }
        }
      }
    }
  }

  Future<void> warmLibrary() async {
    final shows = <String, ({ImdbTitle show, Set<int> seasons})>{};
    for (final e in ref.read(libraryProvider)) {
      final show = e.item.series ?? e.item.title;
      final s = shows.putIfAbsent(
        show.id,
        () => (show: show, seasons: <int>{}),
      );
      if (e.item.series != null && e.item.season != null) {
        s.seasons.add(e.item.season!);
      }
    }
    for (final (:show, :seasons) in shows.values) {
      final keys = [show.id, for (final n in seasons) '${show.id}/$n'];
      if (keys.every(warmed.contains)) continue;
      if (!ref.mounted || !ref.read(onlineProvider)) return;
      await _warmTitle(ref, show, seasons);
      warmed.addAll(keys);
    }
  }

  Future<void> warm() async {
    if (!ref.mounted) return;
    if (running) {
      // Picked up once the current pass ends, against the latest library.
      again = true;
      return;
    }
    if (!ref.read(onlineProvider)) return;
    running = true;
    try {
      do {
        again = false;
        await Future.wait([
          warmLibrary().catchError((Object error) {
            _log.info('Offline title warm-up stopped', error);
          }),
          warmSegments(),
        ]);
      } while (again && ref.mounted && ref.read(onlineProvider));
    } on Object catch (error) {
      // Left unmarked, so the next change or reconnection tries again.
      _log.info('Offline warm-up stopped', error);
    } finally {
      running = false;
    }
  }

  ref.listen(libraryProvider, (_, _) => warm());
  ref.listen(settingsProvider.select((s) => s.skip), (_, _) => warm());
  ref.listen(onlineProvider, (was, online) {
    if (was == false && online) {
      // Retry any lookups interrupted by the lost connection. Fresh responses
      // are served from the shared network cache.
      warmedSegments.clear();
      warm();
    }
  });
  Future.microtask(warm);
});

Future<void> _warmTitle(Ref ref, ImdbTitle show, Set<int> seasons) async {
  final details = await ref.read(titleDetailsProvider(show.id).future);
  final cache = ref.read(imageCacheProvider);
  for (final image in {
    ?(details.title.poster ?? show.poster),
    ?details.backdropCandidate,
  }) {
    for (final width in _artworkWidths) {
      final url = imdbImageUrl(image.url, width: width.toDouble());
      if (await cache.getFileFromCache(url) == null) {
        await cache.downloadFile(url);
      }
    }
  }
  final imdb = ref.read(imdbRepositoryProvider);
  for (final season in seasons) {
    // The same first page the episode list asks for, so it is cached.
    await imdb.getEpisodes(
      show.id,
      season,
      limit: SeasonEpisodesNotifier.pageSize,
    );
  }
}
