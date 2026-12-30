import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/focus_playback.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';
import '../support/fake_torrents.dart';

class _Transport extends FakePlayback {
  @override
  Future<void> play() async => _set(true);
  @override
  Future<void> pause() async => _set(false);

  void _set(bool playing) {
    state = state.copyWith(playing: playing);
    emitPlaying(playing);
  }
}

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
  final next = PlaybackItem(
    title: ImdbTitle(id: 'tt2', title: 'Next'),
  );
  final first = _candidate(1), second = _candidate(2);
  late _Transport native;
  late Player player;
  late FakeStreamingEngine engine;
  late TorrentPlayback playback;
  late PlaybackIntent intent;
  Completer<void>? opening;

  setUp(() {
    opening = null;
    native = _Transport();
    player = Player(platformPlayer: native);
    engine = FakeStreamingEngine();
    playback = TorrentPlayback(
      player: player,
      engine: engine,
      fetchMetadata: (_, _) async => Uint8List.fromList([100, 101]),
      configFor: (_) async {
        await opening?.future;
        return TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path);
      },
      find: (_, _) async => TorrentResolution(
        query: TorrentQuery(title: 'Movie'),
        candidates: [first, second],
        failures: [],
      ),
      outputReady: () async {},
    );
    intent = PlaybackIntent(player, playback);
  });
  tearDown(() async {
    intent.dispose();
    await playback.close();
    playback.dispose();
    await player.dispose();
    await engine.updates.close();
  });

  test('playback starts on its own when nobody paused', () async {
    await playback.play(item, torrent: first);
    expect(player.state.playing, isTrue);
    expect(intent.playing, isTrue);
  });

  test('a pause while loading holds what opens until Play', () async {
    opening = Completer();
    final started = playback.play(item, torrent: first);
    await settlePlayback();
    expect(intent.playing, isTrue, reason: 'it is about to play');
    await intent.toggle();
    expect(intent.playing, isFalse);
    opening!.complete();
    await started;
    await settlePlayback();
    expect(playback.status.value!.stage, StreamStage.streaming);
    expect(player.state.playing, isFalse);
    await intent.toggle();
    expect(player.state.playing, isTrue);
  });

  test('switching torrents and items while paused stays paused', () async {
    await playback.play(item, torrent: first);
    await intent.pause();
    await playback.switchTo(second);
    await settlePlayback();
    expect(player.state.playing, isFalse);
    await playback.play(next, torrent: first);
    await settlePlayback();
    expect(player.state.playing, isFalse);
  });

  test('coming back to the app does not undo a sleep timer', () async {
    await playback.play(item, torrent: first);
    final focus = FocusPlayback(
      isPlaying: () => player.state.playing,
      pause: player.pause,
      play: intent.resume,
    );
    await focus.change(AppLifecycleState.inactive, enabled: true);
    expect(player.state.playing, isFalse);
    // Runs out while away.
    await intent.pause();
    await focus.change(AppLifecycleState.resumed, enabled: true);
    expect(player.state.playing, isFalse);

    await intent.play();
    await focus.change(AppLifecycleState.inactive, enabled: true);
    await focus.change(AppLifecycleState.resumed, enabled: true);
    expect(player.state.playing, isTrue, reason: 'nobody stopped it');
  });

  test('what opens in the background starts on return', () async {
    var here = false;
    intent.allowed = () => here;
    await playback.play(item, torrent: first);
    await settlePlayback();
    expect(player.state.playing, isFalse);
    await intent.release();
    expect(player.state.playing, isFalse);
    here = true;
    await intent.release();
    expect(player.state.playing, isTrue);
    // Nothing is held any more: a pause is not undone by the next return.
    await intent.pause();
    await intent.release();
    expect(player.state.playing, isFalse);
  });
}
