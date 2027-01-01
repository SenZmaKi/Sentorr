import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../sync/session/session_host.dart';
import 'cache_ranges.dart';
import 'engine.dart';
import 'linked/linked_player.dart';
import 'listenable_views.dart';
import 'local_tracks.dart';
import 'playback_controls.dart';
import 'session.dart';
import 'stream/stream_status.dart';

/// What the player's controls act on: playback here, or on another device
/// when only that is open.
final playbackControlsProvider = Provider.autoDispose<PlaybackControls>(
  (ref) =>
      ref.watch(linkedControlsProvider) ?? ref.watch(localControlsProvider),
);

/// Controls for the engine in this app. Lives, as the engine does, while the
/// player page is mounted.
final localControlsProvider = Provider.autoDispose<PlaybackControls>((ref) {
  final controls = LocalPlaybackControls(
    ref.watch(playbackEngineProvider),
    ref.read(playerSessionProvider.notifier),
  );
  ref.listen(playerSessionProvider, (_, _) => controls.sessionChanged());
  ref.onDispose(ref.read(sessionHostProvider).attach(controls));
  final open = ref.read(openLocalControlsProvider)..value = controls;
  ref.onDispose(() {
    if (open.value == controls) open.value = null;
  });
  return controls;
});

/// [localControlsProvider] while there is one, for what must not open a player
/// by asking. Tells of changes while providers are built, so listeners must
/// wait before reading any.
final openLocalControlsProvider = Provider<ValueNotifier<PlaybackControls?>>(
  (_) => ValueNotifier(null),
);

/// Controls over the engine and session in this app. Every value is read from
/// them when asked for; nothing is kept here.
class LocalPlaybackControls extends PlaybackControls {
  LocalPlaybackControls(this._engine, this._session);

  final PlaybackEngine _engine;
  final PlayerSessionNotifier _session;
  final _sessionChanges = Changes();

  @override
  LocalPlayback get local => LocalPlayback(_engine, _session);

  void sessionChanged() => _sessionChanges.notify();

  @override
  late final session = ListenableView(_sessionChanges, () => _session.session);
  @override
  ValueListenable<StreamStatus?> get status => _engine.streaming.status;
  @override
  late final playing = ListenableView(
    _engine.intent,
    () => _engine.intent.playing,
  );
  @override
  late final running = _value((s) => s.playing, () => _state.playing);
  @override
  ValueListenable<bool> get buffering => _engine.buffering;
  @override
  late final completed = _value(
    (s) => s.completed,
    () => _state.completed && !_engine.streaming.cutShort,
  );
  @override
  late final position = _value((s) => s.position, () => _state.position);
  @override
  late final duration = _value((s) => s.duration, () => _state.duration);
  @override
  late final speed = _value((s) => s.rate, () => _state.rate);
  @override
  late final volume = _value((s) => s.volume, () => _state.volume);
  @override
  late final buffered = bufferedSpans(status, _engine.cacheRanges);
  @override
  late final tracks = LocalTracks(
    _engine.player,
    failed: _engine.streaming.audio.failed,
  );
  @override
  late final captions = ListenableView(
    _engine.streaming.subtitles,
    () => localCaptions(_engine.streaming.subtitles),
  );
  @override
  late final delays = ListenableView<PlaybackDelays>(
    _engine.delay,
    () => (
      audio: _engine.delay.audio,
      captions: _engine.delay.subtitles,
      remembered: _engine.delay.remembers,
    ),
  );

  PlayerState get _state => _engine.player.state;

  ListenableView<T> _value<T>(
    Stream<T> Function(PlayerStream) stream,
    T Function() read,
  ) => ListenableView(StreamChanges(stream(_engine.player.stream)), read);

  @override
  Future<void> play() => _engine.intent.play();
  @override
  Future<void> pause() => _engine.intent.pause();
  @override
  Future<void> toggle() => _engine.intent.toggle();
  @override
  Future<void> seek(Duration position) => _engine.seek(position);
  @override
  Future<void> setSpeed(double speed) => _engine.setRate(speed);
  @override
  Future<void> setVolume(double volume) => _engine.setVolume(volume);
  @override
  Future<double> toggleMute() => SynchronousFuture(_engine.volume.toggleMute());

  @override
  void chooseAudio(String id) {
    final track = _state.tracks.audio.where((t) => t.id == id).firstOrNull;
    if (track != null) _engine.streaming.audio.choose(track);
  }

  @override
  void chooseCaptions(String id) {
    final captions = _engine.streaming.subtitles;
    for (final track in captions.embedded) {
      if (captionTrackId(track) == id) return captions.chooseTrack(track);
    }
    for (final download in captions.files) {
      if (captionFileId(download) == id) {
        return captions.chooseFile(download.file.index);
      }
    }
  }

  @override
  void setCaptions(bool on) {
    final captions = _engine.streaming.subtitles;
    on ? captions.on() : captions.off();
  }

  @override
  void setAudioDelay(Duration delay) =>
      unawaited(_engine.delay.setAudio(delay));
  @override
  void setCaptionDelay(Duration delay) =>
      unawaited(_engine.delay.setSubtitles(delay));

  /// The viewer's own move to another item plays it, even from a pause.
  @override
  void next() {
    _engine.intent.wanted = true;
    _session.next();
  }

  @override
  void jump(int index) {
    _engine.intent.wanted = true;
    _session.jump(index);
  }

  @override
  void retry() {
    final item = _session.queue?.current;
    if (item == null) return _session.retry();
    unawaited(_engine.reopen(item));
  }

  @override
  void retryNext() => _session.retryNext();
  @override
  void close() => _session.close();
}

/// What of the video can play now: what is downloaded where its index says,
/// or, without one, what the player holds.
ValueListenable<List<TimelineSpan>> bufferedSpans(
  ValueListenable<StreamStatus?> status,
  ValueListenable<List<TimelineSpan>> cached,
) => ListenableView(Listenable.merge([status, cached]), () {
  final now = status.value;
  if (now?.hasDownloadedTimeline == true) return now!.downloadedSpans;
  return now?.stage == StreamStage.streaming ? cached.value : const [];
});
