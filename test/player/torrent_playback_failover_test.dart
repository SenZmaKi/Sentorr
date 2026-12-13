import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';
import '../support/fake_torrents.dart';

TorrentCandidate _candidate(int id) => TorrentCandidate(
  release: fakeRelease(id),
  score: 1,
  qualityScore: 1,
  availabilityScore: 1,
  sizeScore: 1,
  requiresFileSelection: false,
);

String? _hashOf(TorrentSource source) => switch (source) {
  TorrentMetadataSource(:final expectedInfoHash) => expectedInfoHash,
  _ => null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final item = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Movie'),
  );
  final next = PlaybackItem(
    title: ImdbTitle(id: 'tt2', title: 'Next'),
  );
  final first = _candidate(1), second = _candidate(2), third = _candidate(3);
  final options = TorrentResolution(
    query: TorrentQuery(title: 'Movie'),
    candidates: [first, second, third],
    failures: [],
  );
  late FakePlayback native;
  late Player player;
  late FakeStreamingEngine engine;
  late TorrentPlayback playback;

  TorrentPlayback makePlayback({PeerLookup? peers}) => TorrentPlayback(
    player: player,
    engine: engine,
    fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
    configFor: (_) async =>
        TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
    find: (_, _) async => options,
    outputReady: () async {},
    peerLookup: peers,
    stopTimeout: const Duration(milliseconds: 100),
  );

  setUp(() {
    native = FakePlayback();
    player = Player(platformPlayer: native);
    engine = FakeStreamingEngine();
    playback = makePlayback();
  });
  tearDown(() async {
    native.stopGate?.complete();
    await playback.close();
    playback.dispose();
    await player.dispose();
    await engine.updates.close();
  });

  test(
    'a full disk surfaces its error instead of trying other torrents',
    () async {
      await playback.play(item, torrent: first, options: options);
      final hash = first.release.infoHash;
      final snapshot = TorrentSnapshot(
        infoHash: hash,
        savePath: Directory.systemTemp.path,
        storage: TorrentStorage.cached,
        error: 'No space left on device',
      );
      engine.snapshots[hash] = snapshot;
      engine.updates.add([snapshot]);
      await settlePlayback();
      final status = playback.status.value!;
      expect(status.stage, StreamStage.failed);
      expect(status.next, isNull);
      expect(status.problem, contains('No space left on device'));
      expect(engine.released, isNotEmpty);
      await Future<void>.delayed(TorrentPlayback.switchDelay ~/ 40);
      expect(engine.sources, hasLength(1));
    },
  );

  test('a failed device continues from this device\'s kept stream', () async {
    final peer = PeerFile(
      Uri.parse('http://127.0.0.1/peer'),
      'Phone',
      torrent: first,
      fileIndex: 0,
    ).withCached(CachedPlayback(second, 0));
    playback.dispose();
    playback = makePlayback(
      peers: (_, excluded) async => excluded.contains(peer.url) ? null : peer,
    );
    await playback.play(item);
    expect(native.opened.single.uri, peer.url.toString());
    native.state = native.state.copyWith(position: const Duration(seconds: 30));
    expect(playback.unplayable(), isTrue);
    await settlePlayback();
    expect(engine.sources.map(_hashOf), [second.release.infoHash]);
    expect(playback.status.value!.stage, StreamStage.streaming);
    expect(native.opened.last.start, const Duration(seconds: 30));
  });

  test('a hung native stop cannot block the next play', () async {
    await playback.play(item, torrent: first);
    native.stopGate = Completer<void>();
    await playback
        .play(next, torrent: second)
        .timeout(const Duration(seconds: 2));
    expect(playback.item, next);
    expect(playback.status.value!.stage, StreamStage.streaming);
    expect(playback.status.value!.torrent, second);
  });
}
