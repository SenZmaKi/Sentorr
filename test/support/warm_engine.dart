import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import 'fake_playback.dart';

/// Opens at once, unless held by [gate], at the position it is given.
class WarmPlayer extends FakePlayback {
  Completer<void>? gate;
  bool played = false;

  /// Asked to play, it never does.
  bool stalls = false;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    await gate?.future;
    await super.open(playable, play: play);
    played |= play;
    state = state.copyWith(
      playing: play && !stalls,
      duration: const Duration(hours: 1),
      width: 1920,
      position: (playable as Media).start ?? Duration.zero,
    );
  }

  @override
  Future<void> play() async {
    if (stalls) return;
    played = true;
    state = state.copyWith(playing: true);
    emitPlaying(true);
  }

  @override
  Future<void> pause() async {
    state = state.copyWith(playing: false);
    emitPlaying(false);
  }
}

/// The real stream and intent over a [WarmPlayer], without a native engine.
class WarmTestEngine implements PlaybackEngine {
  WarmTestEngine() {
    intent = PlaybackIntent(player, streaming);
  }

  final native = WarmPlayer();

  /// How long a seek takes to show its picture.
  Duration seekTime = Duration.zero;
  bool disposed = false;
  Object? _request;
  String? _opened;

  @override
  late final player = Player(platformPlayer: native);
  @override
  late final streaming = TorrentPlayback(
    player: player,
    engine: FakeStreamingEngine(),
    configFor: (_) async => throw StateError('a torrent was started'),
    find: (_, _) async => throw StateError('a search was started'),
    fetchMetadata: (_, _) async => throw StateError('a torrent was started'),
    outputReady: () async {},
  );
  @override
  late final PlaybackIntent intent;
  @override
  PlayerState get state => player.state;
  @override
  PlayerStream get stream => player.stream;
  @override
  int seekGeneration = 0;
  @override
  void Function(Duration)? onSeeked;
  @override
  Future<void> Function()? beforeDispose;
  @override
  void Function(PlaybackPreferences Function(PlaybackPreferences))?
  get savePreferences => null;

  @override
  Future<bool> holdsFrame() async => true;
  @override
  Future<void> silence() async {}
  @override
  void followSettings() {}
  @override
  void claim(Object? requestKey) => _request = requestKey;

  @override
  Future<void> open(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    OfflineSource? source,
    bool pinSource = false,
    bool remembered = false,
    Object? requestKey,
  }) async {
    if (item.id == _opened && identical(requestKey, _request)) return;
    _opened = item.id;
    _request = requestKey;
    await streaming.play(
      item,
      start: start,
      source: source,
      pinSource: pinSource,
    );
  }

  @override
  Future<void> seek(Duration position) async {
    seekGeneration++;
    if (seekTime > Duration.zero) await Future<void>.delayed(seekTime);
    await streaming.seek(position);
    native.emitPosition(position);
  }

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await beforeDispose?.call();
    intent.dispose();
    await streaming.close();
    streaming.dispose();
    await player.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
