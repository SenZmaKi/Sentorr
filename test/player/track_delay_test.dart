import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/parked_stream.dart';
import 'package:sentorr/player/stream/torrent_file_key.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/player/track_delay.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_library.dart';
import '../support/fake_playback.dart';
import '../support/fake_torrents.dart';

const _late = Duration(milliseconds: 300);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePlayback native;
  late Player player;
  late Map<String, FileDelays> saved;

  /// What libmpv last took, and what holds or refuses its next writes.
  late Map<String, String> applied;
  Completer<void>? gate;
  var refuse = false;

  TrackDelay delayFor(ValueListenable<StreamStatus?> status) => TrackDelay(
    player,
    status,
    saved: (file) => saved[file],
    remember: (file, value) => saved = value.rememberIn(saved, file),
    setProperty: (property, value) async {
      await gate?.future;
      if (refuse) throw StateError('refused');
      applied[property] = value;
    },
  );

  setUp(() {
    native = FakePlayback();
    player = Player(platformPlayer: native);
    saved = {};
    applied = {};
    gate = null;
    refuse = false;
  });
  tearDown(() => player.dispose());

  group('by status', () {
    late ValueNotifier<StreamStatus?> status;
    late TrackDelay delay;
    setUp(() => delay = delayFor(status = ValueNotifier(null)));
    tearDown(() {
      delay.dispose();
      status.dispose();
    });

    void open(String? file) {
      status.value = const StreamStatus(stage: StreamStage.connecting);
      status.value = StreamStatus(stage: StreamStage.preparing, fileKey: file);
      status.value = StreamStatus(stage: StreamStage.streaming, fileKey: file);
    }

    test('returns with its file and not with another', () async {
      open('a:0');
      await delay.setAudio(_late);
      await delay.setSubtitles(-_late);
      open('a:1');
      await settlePlayback();
      expect(delay.current.isZero, isTrue);
      expect(applied, {'audio-delay': '0.0', 'sub-delay': '0.0'});
      open('a:0');
      await settlePlayback();
      expect(delay.audio, _late);
      expect(applied, {'audio-delay': '0.3', 'sub-delay': '-0.3'});
      await delay.setAudio(Duration.zero);
      await delay.setSubtitles(Duration.zero);
      expect(saved, isEmpty);
    });

    test('a slow restore never lands on the file opened since', () async {
      saved = {
        'a:0': const FileDelays(audio: _late),
        'b:0': const FileDelays(audio: Duration(seconds: 2)),
      };
      final slow = gate = Completer<void>();
      open('a:0');
      await settlePlayback();
      open('b:0');
      open('c:0');
      expect(delay.audio, Duration.zero);
      slow.complete();
      await settlePlayback();
      expect(applied['audio-delay'], '0.0');
      expect(saved.keys, ['a:0', 'b:0']);
    });

    test('transfer updates and a reconnect leave it alone', () async {
      open('a:0');
      await delay.setAudio(_late);
      saved = {};
      status.value = status.value!.copyWith(
        transfer: const TorrentStreamState(),
      );
      status.value = const StreamStatus(stage: StreamStage.reconnecting);
      status.value = const StreamStatus(
        stage: StreamStage.preparing,
        fileKey: 'a:0',
      );
      expect(delay.audio, _late);
    });

    test('a file without a name is adjusted but not remembered', () async {
      status.value = const StreamStatus(stage: StreamStage.preparing);
      await delay.setAudio(_late);
      status.value = status.value!.copyWith(stage: StreamStage.streaming);
      expect(delay.audio, _late);
      expect(delay.remembers, isFalse);
      expect(saved, isEmpty);
      status.value = const StreamStatus(stage: StreamStage.reconnecting);
      status.value = const StreamStatus(stage: StreamStage.preparing);
      expect(delay.audio, _late);
      status.value = null;
      status.value = const StreamStatus(stage: StreamStage.preparing);
      expect(delay.audio, Duration.zero);
    });

    test('a refused change does not stop the next', () async {
      open('a:0');
      refuse = true;
      await delay.setAudio(_late);
      refuse = false;
      await delay.setAudio(_late * 2);
      expect(applied['audio-delay'], '0.6');
    });
  });

  group('wherever the file plays from', () {
    final item = PlaybackItem(
      title: ImdbTitle(id: 'tt1', title: 'Movie'),
    );
    TorrentCandidate candidate(int id) => TorrentCandidate(
      release: fakeRelease(id),
      score: 1,
      qualityScore: 1,
      availabilityScore: 1,
      sizeScore: 1,
      requiresFileSelection: false,
    );
    final first = candidate(1), second = candidate(2);
    final key = torrentFileKey(first.release.infoHash, 0);
    late FakeStreamingEngine engine;
    late TorrentPlayback playback;
    late TrackDelay delay;
    OfflineSource? source;

    setUp(() {
      source = null;
      engine = FakeStreamingEngine();
      playback = TorrentPlayback(
        player: player,
        engine: engine,
        fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
        parked: ParkedStreams(),
        configFor: (_) async =>
            TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
        find: (_, _) async => throw StateError('unused'),
        outputReady: () async {},
        offline: (_) => source,
      );
      delay = delayFor(playback.status);
    });
    tearDown(() async {
      delay.dispose();
      await playback.close();
      playback.dispose();
      await engine.updates.close();
    });

    test('a stream, a parked one, a download, a cache and a device', () async {
      final folder = await Directory.systemTemp.createTemp('delays');
      addTearDown(() => folder.delete(recursive: true));
      final file = await File('${folder.path}/movie.mkv').writeAsBytes([1]);
      await playback.play(item, torrent: first);
      expect(playback.status.value!.stage, StreamStage.streaming);
      await delay.setAudio(_late);
      expect(saved.keys, [key]);

      await playback.play(item, torrent: second);
      expect(delay.audio, Duration.zero);
      await playback.play(item, torrent: first);
      expect(delay.audio, _late);
      await playback.park();
      applied.clear();
      await playback.play(item);
      expect(playback.status.value!.fileKey, key);
      expect(delay.audio, _late);

      for (final from in [
        LocalFile(file.path, fileKey: key),
        CachedPlayback(first, 0),
        DownloadTorrent(first, 0),
        PeerFile(
          Uri.parse('http://127.0.0.1/movie'),
          'Phone',
          torrent: first,
          fileIndex: 0,
        ),
      ]) {
        source = null;
        await playback.play(item, torrent: second);
        expect(delay.audio, Duration.zero);
        source = from;
        await playback.play(item);
        expect(playback.status.value!.stage, StreamStage.streaming);
        expect(delay.audio, _late, reason: '${from.runtimeType}');
      }
    });

    test('a finished download is named after its torrent file', () async {
      final folder = await Directory.systemTemp.createTemp('delays');
      addTearDown(() => folder.delete(recursive: true));
      final file = await File('${folder.path}/movie.mkv').writeAsBytes([1]);
      final container = ProviderContainer(
        overrides: [
          downloadsProvider.overrideWith((ref) => Stream.value(const [])),
          ...libraryOverrides([
            LibraryEntry(
              item: item,
              downloadId: 'd1',
              release: first.release,
              fileIndex: 0,
              path: file.path,
              addedAt: DateTime(2026),
            ),
          ]),
        ],
      );
      addTearDown(container.dispose);
      final source = container.read(
        Provider((ref) => offlineSourceFor(ref, item)),
      );
      expect((source as LocalFile).fileKey, key);
    });

    test('is in place before the file opens', () async {
      saved = {key: const FileDelays(audio: _late)};
      String? atOpen;
      native.onOpen = () => atOpen = applied['audio-delay'];
      await playback.play(item, torrent: first);
      expect(atOpen, '0.3');
    });

    test('a quick switch keeps each file its own', () async {
      saved = {key: const FileDelays(audio: _late)};
      final slow = gate = Completer<void>();
      final opening = playback.play(item, torrent: first);
      await settlePlayback();
      final replaced = playback.play(item, torrent: second);
      slow.complete();
      await Future.wait([opening, replaced]);
      await settlePlayback();
      expect(playback.status.value!.torrent, second);
      expect(delay.audio, Duration.zero);
      expect(applied['audio-delay'], '0.0');
      expect(saved.keys, [key]);
    });
  });
}
