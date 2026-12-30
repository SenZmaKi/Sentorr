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
  late FakePlayback native;
  late Player player;
  late FakeStreamingEngine engine;
  late TorrentPlayback playback;
  late File file;
  OfflineSource? saved;
  String? concern;
  Duration? delay = const Duration(seconds: 30);
  final searched = <bool>[];

  setUp(() {
    saved = concern = null;
    delay = const Duration(seconds: 30);
    searched.clear();
    final dir = Directory.systemTemp.createTempSync('sentorr_sources');
    addTearDown(() => dir.deleteSync(recursive: true));
    file = File('${dir.path}/movie.mkv')..createSync();
    native = FakePlayback();
    player = Player(platformPlayer: native);
    engine = FakeStreamingEngine();
    playback = TorrentPlayback(
      player: player,
      engine: engine,
      fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
      configFor: (_) async =>
          TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
      find: (_, _) async => options,
      discover: (_, _, {search = true}) async {
        searched.add(search);
        return (
          source: saved,
          torrents: saved == null && search ? options : null,
        );
      },
      compromise: (_) => concern,
      promptDelay: () => delay,
      outputReady: () async {},
    );
  });
  tearDown(() async {
    await playback.close();
    playback.dispose();
    await player.dispose();
    await engine.updates.close();
  });

  test('a remembered torrent gives way to a finished download', () async {
    saved = LocalFile(file.path);
    await playback.play(
      item,
      torrent: first,
      remembered: true,
      start: const Duration(minutes: 9),
    );
    expect(engine.sources, isEmpty);
    expect(playback.status.value!.localFile, file.path);
    expect(native.opened.single.start, const Duration(minutes: 9));
    expect(searched, [false], reason: 'its torrent is already known');
  });

  test('a remembered torrent streams when there is no copy', () async {
    await playback.play(item, torrent: second, remembered: true);
    expect(playback.status.value!.torrent, same(second));
    expect(playback.status.value!.stage, StreamStage.streaming);
  });

  test('a torrent the viewer chose skips the download', () async {
    saved = LocalFile(file.path);
    await playback.play(item, torrent: first);
    expect(searched, isEmpty);
    expect(playback.status.value!.torrent, same(first));
  });

  test('a missing download stops to ask rather than streaming', () async {
    saved = const MissingFile('/gone/movie.mkv');
    await playback.play(item);
    final status = playback.status.value!;
    expect(status.stage, StreamStage.failed);
    expect(status.localFile, '/gone/movie.mkv');
    expect(status.problem, contains('missing'));
    expect(engine.sources, isEmpty);
    // The viewer asks for a stream instead.
    await playback.switchTo(first);
    expect(playback.status.value!.stage, StreamStage.streaming);
    expect(playback.status.value!.localFile, isNull);
  });

  test('a file that vanishes before it opens asks the same way', () async {
    saved = LocalFile(file.path);
    file.deleteSync();
    await playback.play(item);
    expect(playback.status.value!.stage, StreamStage.failed);
    expect(playback.status.value!.localFile, file.path);
    expect(engine.sources, isEmpty);
    file.createSync();
  });

  test('a file that refuses to open keeps its way to recovery', () async {
    saved = LocalFile(file.path);
    native.failOpen = true;
    await playback.play(item);
    final status = playback.status.value!;
    expect(status.stage, StreamStage.failed);
    expect(status.localFile, file.path);
    expect(status.problem, contains('incomplete or damaged'));
  });

  test('a compromise found for the queue waits for the viewer', () async {
    concern = 'Only 720p was found.';
    await playback.play(item);
    final status = playback.status.value!;
    expect(status.stage, StreamStage.switching);
    expect(status.compromising, isTrue);
    expect(status.problem, 'Only 720p was found.');
    expect(status.next, same(first));
    expect(status.retryDelay, delay);
    expect(engine.sources, isEmpty);
    playback.switchNow();
    await settlePlayback();
    expect(playback.status.value!.stage, StreamStage.streaming);
  });

  test('a compromise goes ahead after the set delay', () async {
    concern = 'Only 720p was found.';
    delay = const Duration(milliseconds: 20);
    await playback.play(item);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await settlePlayback();
    expect(playback.status.value!.torrent, same(first));
    expect(playback.status.value!.stage, StreamStage.streaming);
  });

  test('with countdowns off a compromise waits to be accepted', () async {
    concern = 'Only 720p was found.';
    delay = null;
    await playback.play(item);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final status = playback.status.value!;
    expect(status.compromising, isTrue);
    expect(status.retryAt, isNull);
    expect(engine.sources, isEmpty);
    playback.switchNow();
    await settlePlayback();
    expect(playback.status.value!.stage, StreamStage.streaming);
  });

  test('with countdowns off a failed torrent waits for the viewer', () async {
    delay = null;
    native.failOpen = true;
    await playback.play(item, torrent: first, options: options);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final status = playback.status.value!;
    expect(status.stage, StreamStage.switching);
    expect(status.next, same(second));
    expect(status.retryAt, isNull);
    native.failOpen = false;
    playback.switchNow();
    await settlePlayback();
    expect(playback.status.value!.torrent, same(second));
    expect(playback.status.value!.stage, StreamStage.streaming);
  });

  test('a torrent that plays after failing is no longer failed', () async {
    native.failOpen = true;
    await playback.play(item, torrent: first, options: options);
    expect(playback.status.value!.failed, {first.release.infoHash});
    expect(playback.status.value!.retryDelay, delay);
    native.failOpen = false;
    await playback.switchTo(first);
    expect(playback.status.value!.stage, StreamStage.streaming);
    expect(playback.status.value!.failed, isEmpty);
  });
}
