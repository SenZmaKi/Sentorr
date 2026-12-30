import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';
import '../support/caption_player.dart';

class CaptionEngine extends FakeStreamingEngine {
  Set<int> wanted = {};
  @override
  Future<void> fetch(String infoHash, String owner, Set<int> files) async {
    wanted = files;
  }
}

const file = TorrentStreamFile(
  index: 1,
  path: 'Movie.en.srt',
  length: 100,
  isPadFile: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CaptionPlayer native;
  late Player player;
  late CaptionEngine engine;
  late TorrentStreamSession session;
  late PlaybackSubtitles captions;
  setUp(() async {
    native = CaptionPlayer();
    player = Player(platformPlayer: native);
    engine = CaptionEngine();
    session = TorrentStreamSession(
      engine: engine,
      config: TorrentStreamConfig(cacheDirectory: '/tmp'),
    );
    await session.open(
      TorrentSource.metadata(
        Uint8List.fromList([1]),
        expectedInfoHash: '0123456789012345678901234567890123456789',
      ),
    );
    captions = PlaybackSubtitles(player);
    captions.watch(session, [file]);
    captions.opened();
    await settlePlayback();
  });
  tearDown(() async {
    await captions.reset();
    captions.dispose();
    await session.close();
    await player.dispose();
    await engine.updates.close();
  });
  Future<void> progress(int bytes, {String? error}) async {
    engine.updates.add([
      TorrentSnapshot(
        infoHash: '0123456789012345678901234567890123456789',
        savePath: '/tmp/movie',
        storage: TorrentStorage.temporary,
        fileBytes: [0, bytes],
        error: error,
      ),
    ]);
    await settlePlayback();
  }

  test(
    'preferred language selects numbered tracks and respects manual choices',
    () async {
      const german = SubtitleTrack('2', '7_German', null);
      const english = SubtitleTrack('3', '3_English', 'und');
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [german, english]),
        track: native.state.track.copyWith(subtitle: german),
      );
      final defaults = PlaybackSubtitles(
        player,
        defaultEnabled: true,
        preferredLanguage: () => 'English',
      );
      addTearDown(defaults.dispose);
      defaults.opened();
      await settlePlayback();
      expect(defaults.embeddedTrack, english);
      expect(native.selected.last, english);
      defaults.chooseTrack(german);
      native.emitTracks();
      await settlePlayback();
      expect(defaults.embeddedTrack, german);
      defaults.off();
      native.emitTracks();
      await settlePlayback();
      expect(defaults.enabled, isFalse);
    },
  );

  test(
    'late preferred track replaces fallback until a manual choice',
    () async {
      const german = SubtitleTrack('2', 'German', 'deu');
      const croatian = SubtitleTrack('3', '16_hrv', null);
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [german]),
      );
      final defaults = PlaybackSubtitles(
        player,
        defaultEnabled: true,
        preferredLanguage: () => 'Croatian',
      );
      addTearDown(defaults.dispose);
      defaults.opened();
      await settlePlayback();
      expect(defaults.embeddedTrack, german);
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [german, croatian]),
      );
      native.emitTracks();
      await settlePlayback();
      expect(defaults.embeddedTrack, croatian);
    },
  );

  test(
    'preferred sidecar waits for download instead of using other languages',
    () async {
      const german = SubtitleTrack('2', 'German', 'deu');
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [german]),
      );
      final defaults = PlaybackSubtitles(
        player,
        defaultEnabled: true,
        preferredLanguage: () => 'English',
      );
      addTearDown(defaults.dispose);
      defaults.watch(session, [file]);
      defaults.opened();
      await settlePlayback();
      expect(defaults.selectedFile, file.index);
      expect(defaults.embeddedTrack, isNull);
      expect(defaults.visible, isFalse);
      await progress(100);
      expect(native.selected.last.title, 'Movie.en');
      expect(defaults.visible, isTrue);
    },
  );

  test(
    'saved Off suppresses an automatically selected embedded track',
    () async {
      const track = SubtitleTrack('1', 'English', 'en');
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [track]),
        track: native.state.track.copyWith(subtitle: track),
      );
      final defaults = PlaybackSubtitles(player, defaultEnabled: false);
      addTearDown(defaults.dispose);
      defaults.opened();
      expect(defaults.enabled, isFalse);
      expect(defaults.visible, isFalse);
    },
  );

  test(
    'saved On selects late tracks while manual Off remains authoritative',
    () async {
      final defaults = PlaybackSubtitles(player, defaultEnabled: true);
      addTearDown(defaults.dispose);
      defaults.opened();
      expect(defaults.enabled, isTrue);
      const track = SubtitleTrack('1', 'English', 'en');
      native.state = native.state.copyWith(
        tracks: const Tracks(subtitle: [track]),
      );
      native.emitTracks();
      await settlePlayback();
      expect(native.selected.last.id, '1');
      defaults.off();
      await defaults.reset();
      defaults.opened();
      native.emitTracks();
      await settlePlayback();
      expect(defaults.enabled, isFalse);
      expect(defaults.visible, isFalse);
    },
  );

  test('saved On attaches a sidecar when its download completes', () async {
    captions.dispose();
    captions = PlaybackSubtitles(player, defaultEnabled: true);
    captions.watch(session, [file]);
    captions.opened();
    await progress(100);
    expect(captions.visible, isTrue);
    expect(native.selected.last.id, '/tmp/movie/Movie.en.srt');
  });

  test(
    'downloads sidecars and automatically attaches only when verified complete',
    () async {
      expect(engine.wanted, {1});
      captions.on();
      await progress(50);
      expect(captions.enabled, true);
      expect(captions.status, 'Downloading 50%');
      expect(native.selected.where((t) => t.uri), isEmpty);
      await progress(100);
      expect(captions.status, 'Ready');
      expect(native.selected.last.id, '/tmp/movie/Movie.en.srt');
      expect(native.selected.last.uri, true);
      await progress(100);
      expect(native.selected.where((t) => t.uri), hasLength(1));
    },
  );
  test(
    'a completed subtitle recovers after a temporary torrent error',
    () async {
      captions.on();
      await progress(50, error: 'Temporary snapshot failure');
      expect(captions.status, 'Unavailable');
      expect(native.selected.where((t) => t.uri), isEmpty);
      await progress(100);
      expect(captions.status, 'Ready');
      expect(captions.visible, true);
      expect(native.selected.last.id, '/tmp/movie/Movie.en.srt');
    },
  );
  test(
    'verified subtitle remains usable when the torrent reports an error',
    () async {
      captions.on();
      await progress(100, error: 'Another part of the torrent failed');
      expect(captions.status, 'Ready');
      expect(captions.visible, true);
      expect(native.selected.last.id, '/tmp/movie/Movie.en.srt');
    },
  );
  test(
    'native attachment failure stays unavailable on later snapshots',
    () async {
      captions.on();
      native.gate = Completer<void>();
      await progress(100);
      await progress(100);
      native.gate!.completeError(StateError('Subtitle import failed'));
      await settlePlayback();
      expect(captions.status, 'Unavailable');
      await progress(100);
      expect(captions.status, 'Unavailable');
      expect(native.selected.where((t) => t.uri), hasLength(1));
    },
  );
  test('Off during download prevents late automatic activation', () async {
    captions.chooseFile(1);
    await progress(25);
    captions.off();
    await progress(100);
    expect(native.selected.where((t) => t.uri), isEmpty);
    expect(captions.enabled, false);
    captions.on();
    await settlePlayback();
    expect(native.selected.last.uri, true);
  });
  test('item reset ignores old progress and retains captions intent', () async {
    captions.on();
    await captions.reset();
    await progress(100);
    expect(captions.files, isEmpty);
    expect(captions.enabled, true);
    expect(native.selected.where((t) => t.uri), isEmpty);
  });
  test('Off wins when native attachment is already in flight', () async {
    captions.on();
    native.gate = Completer<void>();
    await progress(100);
    captions.off();
    native.gate!.complete();
    await settlePlayback();
    expect(native.selected.last.uri, true);
    expect(captions.enabled, false);
    expect(captions.visible, false);
    expect(native.selected.where((track) => track.id == 'no'), isEmpty);
  });
  test('sidecar Off/On retains selection without reimporting', () async {
    captions.on();
    await progress(100);
    expect(captions.visible, true);
    final calls = native.selected.length;
    for (var i = 0; i < 3; i++) {
      captions.off();
      expect(captions.visible, false);
      captions.on();
      await settlePlayback();
      expect(captions.visible, true);
    }
    expect(native.selected, hasLength(calls));
  });
  test('embedded Off/On retains the native track', () async {
    const track = SubtitleTrack('1', 'English', 'en');
    native.state = native.state.copyWith(
      tracks: const Tracks(subtitle: [track]),
    );
    captions.chooseTrack(track);
    await settlePlayback();
    final calls = native.selected.length;
    captions.off();
    expect(captions.visible, false);
    captions.on();
    await settlePlayback();
    expect(captions.visible, true);
    expect(native.selected, hasLength(calls));
    expect(native.state.track.subtitle, track);
  });
  test('a queued attachment skipped by Off can be enabled later', () async {
    await progress(100);
    captions.on();
    captions.off();
    await settlePlayback();
    expect(native.selected.where((track) => track.uri), isEmpty);
    captions.on();
    await settlePlayback();
    expect(captions.visible, true);
    expect(native.selected.where((track) => track.uri), hasLength(1));
  });
  test('choosing a pending sidecar hides the previous track text', () async {
    const track = SubtitleTrack('1', 'Embedded', 'en');
    captions.chooseTrack(track);
    await settlePlayback();
    expect(captions.visible, true);
    captions.chooseFile(1);
    expect(captions.visible, false);
    await progress(100);
    expect(captions.visible, true);
  });
  test('completion of an unselected sidecar does not activate it', () async {
    await captions.reset();
    const second = TorrentStreamFile(
      index: 2,
      path: 'Movie.fr.srt',
      length: 100,
      isPadFile: false,
    );
    captions.watch(session, [file, second]);
    captions.opened();
    captions.chooseFile(2);
    engine.updates.add([
      const TorrentSnapshot(
        infoHash: '0123456789012345678901234567890123456789',
        savePath: '/tmp/movie',
        storage: TorrentStorage.temporary,
        fileBytes: [0, 100, 50],
      ),
    ]);
    await settlePlayback();
    expect(captions.status, 'Downloading 50%');
    expect(native.selected.where((t) => t.uri), isEmpty);
    engine.updates.add([
      const TorrentSnapshot(
        infoHash: '0123456789012345678901234567890123456789',
        savePath: '/tmp/movie',
        storage: TorrentStorage.temporary,
        fileBytes: [0, 100, 100],
      ),
    ]);
    await settlePlayback();
    expect(native.selected.last.id, '/tmp/movie/Movie.fr.srt');
  });
  test('unsafe sidecar paths are unavailable and never attached', () async {
    await captions.reset();
    const unsafe = TorrentStreamFile(
      index: 1,
      path: '../../outside.srt',
      length: 100,
      isPadFile: false,
    );
    captions.watch(session, [unsafe]);
    captions.opened();
    captions.on();
    await progress(100);
    expect(captions.status, 'Unavailable');
    expect(native.selected.where((t) => t.uri), isEmpty);
  });
  test('imported native tracks do not duplicate sidecar picker rows', () async {
    native.state = native.state.copyWith(
      tracks: const Tracks(subtitle: [SubtitleTrack('1', 'Movie.en', 'en')]),
    );
    captions.chooseFile(1);
    await progress(100);
    native.state = native.state.copyWith(
      tracks: const Tracks(
        subtitle: [
          SubtitleTrack('1', 'Movie.en', 'en'),
          SubtitleTrack('2', 'Movie.en', 'en'),
        ],
      ),
    );
    expect(captions.embedded.map((t) => t.id), ['1']);
  });
  test('finished downloads remain off until captions are requested', () async {
    await progress(100);
    expect(captions.files.single.ready, true);
    expect(native.selected.where((t) => t.uri), isEmpty);
  });

  test('subtitles saved beside a download show, and later ones join', () async {
    final folder = await Directory.systemTemp.createTemp('sentorr-saved-');
    addTearDown(() => folder.delete(recursive: true));
    final video = '${folder.path}/Movie (2024).mkv';
    final french = File('${folder.path}/Movie (2024).fr.srt');
    final english = File('${folder.path}/Movie (2024).en.srt');
    await french.writeAsString('fr');
    await english.writeAsString('en');
    await captions.reset();
    captions.opened();
    captions.showSaved(video, [french]);
    captions.on();
    await settlePlayback();
    expect(captions.selected?.path, french.path);
    expect(captions.visible, isTrue);

    captions.chooseFile(0);
    captions.showSaved(video, [english, french]);
    expect(captions.files.map((f) => f.label), ['fr', 'en']);
    expect(captions.selected?.path, french.path);
  });
}
