import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/media/finder.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

final _cached = CachedPlayback(
  TorrentCandidate(
    release: fakeRelease(1),
    score: 0,
    qualityScore: 0,
    availabilityScore: 0,
    sizeScore: 0,
    requiresFileSelection: false,
  ),
  0,
);

Future<OfflineSource?> _resolve(PeerFile? peer) async {
  final container = ProviderContainer(
    overrides: [
      ...libraryOverrides(),
      cachedPlaybackProvider.overrideWithValue((_) async => _cached),
      peerPlaybackProvider.overrideWithValue((_, _) async => peer),
      torrentSearchProvider.overrideWithValue(
        (_, {cancel, title}) async => TorrentResolution(
          query: TorrentQuery(title: 'Movie'),
          candidates: const [],
          failures: const [],
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final found = await container
      .read(mediaFinderProvider)
      .resolvePlayback(PlaybackItem(title: fakeTitle(1)), CancelToken());
  return found.source;
}

void main() {
  test(
    'a paired device\'s finished file wins over a partial stream cache',
    () async {
      final peer = PeerFile(Uri.parse('http://127.0.0.1/t/d/tt1'), 'Phone');
      final found = await _resolve(peer) as PeerFile;
      expect(found.url, peer.url);
    },
  );

  test('a stream cache wins over a paired device\'s buffered bytes', () async {
    final peer = PeerFile(
      Uri.parse('http://127.0.0.1/t/d/tt1'),
      'Phone',
      buffered: true,
    );
    expect(await _resolve(peer), same(_cached));
  });

  test('a stream cache plays when no paired device has it', () async {
    expect(await _resolve(null), same(_cached));
  });
}
