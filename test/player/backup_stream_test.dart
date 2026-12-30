import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/prepared_stream.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final item = PlaybackItem(
    title: ImdbTitle(id: 'tt1', title: 'Movie'),
  );
  final first = _candidate(1), second = _candidate(2);
  final options = TorrentResolution(
    query: TorrentQuery(title: 'Movie'),
    candidates: [first, second],
    failures: [],
  );
  String? Function(TorrentCandidate) concern = (_) => null;
  late Player player;
  late FakeStreamingEngine engine;
  late PreparedStreams prepared;
  late TorrentPlayback playback;
  Future<TorrentStreamConfig> config(_) async =>
      TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path);

  setUp(() {
    concern = (_) => null;
    player = Player(platformPlayer: FakePlayback());
    engine = FakeStreamingEngine();
    prepared = PreparedStreams(
      create: (item, candidate) => PendingStream(
        item: item,
        candidate: candidate,
        engine: engine,
        configFor: config,
        fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
      ),
    );
    playback = TorrentPlayback(
      player: player,
      engine: engine,
      prepared: prepared,
      compromise: (torrent) => concern(torrent),
      configFor: config,
      fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
      find: (_, _) async => options,
      outputReady: () async {},
      backupGrace: const Duration(milliseconds: 100),
    );
  });
  tearDown(() async {
    prepared.clear();
    await playback.close();
    playback.dispose();
    await player.dispose();
    await engine.updates.close();
  });

  /// Reports [bytes] of the video verified, or playback started when [ready].
  void report(TorrentCandidate torrent, {int bytes = 0, bool ready = false}) {
    final hash = torrent.release.infoHash;
    engine.snapshots[hash] = TorrentSnapshot(
      infoHash: hash,
      savePath: Directory.systemTemp.path,
      storage: TorrentStorage.cached,
      fileBytes: [bytes],
      streams: [
        if (ready)
          const StreamSnapshot(
            id: 1,
            owner: 'stream',
            file: TorrentStreamFile(
              index: 0,
              path: 'video.mkv',
              length: 1000,
              isPadFile: false,
            ),
            startupStatus: 'ready: 2.0 MiB in 1.0s',
          ),
      ],
    );
    engine.updates.add(engine.snapshots.values.toList());
  }

  Future<void> ticks([int n = 2]) =>
      Future<void>.delayed(Duration(milliseconds: 500 * n + 100));

  test('a stalled torrent loses to a backup that delivers', () async {
    await playback.play(item, torrent: first, options: options);
    await ticks();
    expect(prepared.candidateFor(item.id), second);
    expect(playback.status.value!.tryingBackup, isTrue);
    expect(playback.status.value!.torrent, first);
    report(second, bytes: 1000);
    await ticks();
    final status = playback.status.value!;
    expect(status.stage, StreamStage.streaming);
    expect(status.torrent, second);
    expect(status.failed, {first.release.infoHash});
    expect(status.tryingBackup, isFalse);
    // The prepared session plays on rather than being added again.
    expect(engine.sources, hasLength(2));
  });

  test(
    'a first torrent that starts keeps playing and drops the backup',
    () async {
      await playback.play(item, torrent: first, options: options);
      await ticks();
      expect(prepared.candidateFor(item.id), second);
      report(first, bytes: 1000, ready: true);
      await ticks();
      expect(playback.status.value!.torrent, first);
      expect(playback.status.value!.tryingBackup, isFalse);
      expect(prepared.candidateFor(item.id), isNull);
      expect(engine.released, hasLength(1));
    },
  );

  test('a prompt start never touches a second torrent', () async {
    await playback.play(item, torrent: first, options: options);
    report(first, bytes: 1000, ready: true);
    await ticks();
    expect(engine.sources, hasLength(1));
  });

  test('a torrent the viewer picked is left alone', () async {
    await playback.play(item, torrent: second, options: options);
    await ticks();
    expect(engine.sources, hasLength(1));
    await playback.switchTo(first);
    await ticks();
    expect(engine.sources, hasLength(2));
    expect(prepared.candidateFor(item.id), isNull);
  });

  test('a resumed torrent without alternatives searches for one', () async {
    await playback.play(item, torrent: first);
    await ticks();
    expect(prepared.candidateFor(item.id), second);
  });

  test('a backup never compromises unless the first torrent did', () async {
    concern = (t) => t == second ? 'It is 720p.' : null;
    await playback.play(item, torrent: first, options: options);
    await ticks();
    expect(prepared.candidateFor(item.id), isNull);
    expect(playback.status.value!.tryingBackup, isFalse);

    concern = (_) => 'It is 720p.';
    await playback.play(item, torrent: first, options: options);
    await ticks();
    expect(prepared.candidateFor(item.id), second);
  });

  test('closing drops the backup', () async {
    await playback.play(item, torrent: first, options: options);
    await ticks();
    await playback.close();
    expect(prepared.candidateFor(item.id), isNull);
    await settlePlayback();
    expect(engine.owners, isEmpty);
  });
}
