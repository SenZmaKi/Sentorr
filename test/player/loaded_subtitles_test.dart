import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/caption_player.dart';
import '../support/fake_playback.dart';

const _hash = '0123456789012345678901234567890123456789';
const _sidecar = TorrentStreamFile(
  index: 1,
  path: 'Movie.en.srt',
  length: 100,
  isPadFile: false,
);

class _Engine extends FakeStreamingEngine {
  @override
  Future<void> fetch(String infoHash, String owner, Set<int> files) async {}
}

class _Refusing extends CaptionPlayer {
  final refused = <String>{};
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    if (refused.contains(track.id)) throw StateError('unreadable');
    await super.setSubtitleTrack(track);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late _Refusing native;
  late Player player;
  late _Engine engine;
  late TorrentStreamSession session;
  late PlaybackSubtitles captions;
  late String loaded;
  var item = 'movie';
  var preferences = const PlaybackPreferences();

  PlaybackSubtitles open() => PlaybackSubtitles(
    player,
    itemId: () => item,
    saved: () => preferences.items[item],
    onChoose: ({subtitle, enabled}) => preferences = preferences.updateItem(
      item,
      (p) => p.copyWith(subtitle: subtitle, captionsEnabled: enabled),
    ),
  );

  setUp(() async {
    item = 'movie';
    preferences = const PlaybackPreferences();
    folder = await Directory.systemTemp.createTemp('sentorr-loaded-');
    loaded = '${folder.path}/Mine.srt';
    await File(loaded).writeAsString('mine');
    native = _Refusing();
    player = Player(platformPlayer: native);
    engine = _Engine();
    session = TorrentStreamSession(
      engine: engine,
      config: TorrentStreamConfig(cacheDirectory: folder.path),
    );
    await session.open(
      TorrentSource.metadata(Uint8List.fromList([1]), expectedInfoHash: _hash),
    );
    captions = open();
  });
  tearDown(() async {
    captions.dispose();
    await session.close();
    await player.dispose();
    await engine.updates.close();
    if (folder.existsSync()) await folder.delete(recursive: true);
  });

  Future<void> progress(int bytes) async {
    engine.updates.add([
      TorrentSnapshot(
        infoHash: _hash,
        savePath: '/tmp/movie',
        storage: TorrentStorage.temporary,
        fileBytes: [0, bytes],
      ),
    ]);
    await settlePlayback();
  }

  test('a loaded file shows at once and survives torrent updates', () async {
    captions.watch(session, [_sidecar]);
    captions.opened();
    captions.load(loaded);
    await settlePlayback();
    expect(captions.files.map((f) => f.label), ['Movie.en', 'Mine']);
    expect(captions.selected!.path, loaded);
    expect(captions.selectedFile, isNegative);
    expect(captions.visible, isTrue);

    await progress(40);
    await progress(100);
    expect(captions.files.first.ready, isTrue);
    expect(captions.selected!.path, loaded);
    expect(captions.selected!.ready, isTrue);

    engine.updates.addError(StateError('engine stopped'));
    await settlePlayback();
    expect(captions.selected!.ready, isTrue);

    // Watching replaces the torrent's files, and saved ones join.
    captions.watch(session, [_sidecar]);
    expect(captions.selected!.path, loaded);
    final beside = File('${folder.path}/Film.fr.srt');
    await beside.writeAsString('fr');
    captions.showSaved('${folder.path}/Film.mkv', [beside]);
    expect(captions.selected!.path, loaded);
    final indexes = captions.files.map((f) => f.file.index).toList();
    expect(indexes.toSet(), hasLength(indexes.length));
  });

  test('loading it again selects the same row', () async {
    captions.opened();
    captions.load(loaded);
    captions.off();
    captions.load(loaded);
    expect(captions.files, hasLength(1));
    expect(captions.enabled, isTrue);
  });

  test('it stays with its title through a new torrent', () async {
    captions.opened();
    captions.load(loaded);
    captions.chooseTrack(const SubtitleTrack('1', 'English', 'eng'));
    await captions.reset();
    item = 'other';
    captions.opened();
    expect(captions.files, isEmpty);
    await captions.reset();
    item = 'movie';
    captions.watch(session, [_sidecar]);
    captions.opened();
    expect(captions.files.map((f) => f.label), ['Movie.en', 'Mine']);
  });

  test('the choice is remembered after the player closes', () async {
    captions.opened();
    captions.load(loaded);
    captions.dispose();
    captions = open()..opened();
    await settlePlayback();
    expect(captions.enabled, isTrue);
    expect(captions.selected!.path, loaded);
    expect(native.selected.last.id, loaded);
  });

  test('a file since deleted gives way to the usual default', () async {
    captions.opened();
    captions.load(loaded);
    captions.dispose();
    await File(loaded).delete();
    native.state = native.state.copyWith(
      tracks: const Tracks(subtitle: [SubtitleTrack('4', 'English', 'eng')]),
    );
    captions = open()..opened();
    await settlePlayback();
    expect(captions.files, isEmpty);
    expect(captions.embeddedTrack!.id, '4');
  });

  test(
    'a file that will not load is unavailable, and can be tried again',
    () async {
      native.refused.add(loaded);
      captions.opened();
      captions.load(loaded);
      await settlePlayback();
      expect(captions.files.single.status, 'Unavailable');
      expect(captions.visible, isFalse);

      native.refused.clear();
      captions.load(loaded);
      await settlePlayback();
      expect(captions.files.single.ready, isTrue);
      expect(captions.visible, isTrue);
    },
  );

  test('a remembered file that will not load gives way too', () async {
    captions.opened();
    captions.load(loaded);
    captions.dispose();
    native.refused.add(loaded);
    native.state = native.state.copyWith(
      tracks: const Tracks(subtitle: [SubtitleTrack('4', 'English', 'eng')]),
    );
    captions = open()..opened();
    await settlePlayback();
    expect(captions.files.single.failed, isTrue);
    expect(captions.embeddedTrack!.id, '4');
    expect(captions.visible, isTrue);
  });
}
