import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/prepared_stream.dart';
import 'package:sentorr/torrents/anime/episode_mapping.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';

class _AnimeEngine extends FakeStreamingEngine {
  @override
  Future<List<TorrentStreamFile>> metadata(
    String infoHash, {
    Duration? timeout,
  }) async => const [
    TorrentStreamFile(
      index: 0,
      path: 'Shingeki no Kyojin - 03.mkv',
      length: 9999,
      isPadFile: false,
    ),
    TorrentStreamFile(
      index: 1,
      path: 'Shingeki no Kyojin - 62.mkv',
      length: 1000,
      isPadFile: false,
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'countdown preparation carries mapped numbering into the prepared session',
    () async {
      final engine = _AnimeEngine();
      final pending = PendingStream(
        item: PlaybackItem(
          title: ImdbTitle(id: 'tt13611850', title: 'The Door of Hope'),
          series: ImdbTitle(id: 'tt2560140', title: 'Attack on Titan'),
          season: 4,
          episode: 3,
        ),
        candidate: TorrentCandidate(
          release: TorrentRelease(
            source: TorrentSourceId.nyaa,
            name: 'Shingeki - 60-87',
            infoHash: '0123456789abcdef0123456789abcdef01234567',
            magnet: Uri.parse(
              'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567',
            ),
            seeders: 5,
            sizeBytes: 1000,
            isSeasonPack: true,
            episodeMapping: AnimeEpisodeMapping(
              seriesId: 'tt2560140',
              season: 4,
              lastEpisode: 28,
              absoluteOffset: 59,
              numbering: ReleaseNumbering.absolute,
            ),
          ),
          score: 1,
          qualityScore: 1,
          availabilityScore: 1,
          sizeScore: 1,
          requiresFileSelection: true,
        ),
        engine: engine,
        configFor: (_) async =>
            TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
        fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
      );
      try {
        final prepared = await pending.ready;
        expect(prepared.stream.file.index, 1);
        expect(prepared.itemId, 'tt13611850');
        expect(engine.sources, hasLength(1));
      } finally {
        await pending.close();
        expect(engine.owners, isEmpty);
        await engine.updates.close();
      }
    },
  );
}
