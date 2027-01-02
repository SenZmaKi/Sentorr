import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/player/buffering.dart';
import 'package:sentorr/player/cache_ranges.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/picture.dart';
import 'package:sentorr/player/playback_events.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/preview/controller.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/player/subtitle_rendering.dart';
import 'package:sentorr/player/track_delay.dart';
import 'package:sentorr/player/volume.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:torrent_stream/torrent_stream.dart';

import 'fake_playback.dart';

/// Playback that answers play and pause as a real player would.
class TvPlayback extends FakePlayback {
  @override
  Future<void> play() async => _set(true);
  @override
  Future<void> pause() async => _set(false);
  @override
  Future<void> setVolume(double volume) async =>
      state = state.copyWith(volume: volume);
  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  void _set(bool playing) {
    state = state.copyWith(playing: playing);
    emitPlaying(playing);
  }

  void moveTo(Duration position) {
    state = state.copyWith(position: position);
    emitPosition(position);
  }

  void complete() {
    state = state.copyWith(completed: true, playing: false);
    completedController.add(true);
    emitPlaying(false);
  }

  void lasts(Duration duration) {
    state = state.copyWith(duration: duration, width: 1920, height: 1080);
    durationController.add(duration);
    widthController.add(1920);
  }
}

class _Video implements VideoController {
  _Video(this.player);
  @override
  final Player player;
  @override
  final notifier = ValueNotifier(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TvEngine implements PlaybackEngine {
  final playback = TvPlayback();

  /// The delays kept for each file.
  var delays = <String, FileDelays>{};

  /// Every seek asked of the engine.
  final seeks = <Duration>[];

  @override
  late final player = Player(platformPlayer: playback);
  @override
  late final video = _Video(player);
  @override
  late final TorrentPlayback streaming = TvStreaming(player);
  @override
  late final intent = PlaybackIntent(player, streaming);
  @override
  late final cacheRanges = PlaybackCacheRanges.forPlayer(
    player,
    streaming.status,
  );
  @override
  late final previews = PreviewController(
    source: () => null,
    allowed: () => false,
  );
  @override
  late final volume = PlaybackVolume(player, const PlaybackPreferences(), null);
  @override
  late final delay = TrackDelay(
    player,
    streaming.status,
    saved: (file) => delays[file],
    remember: (file, value) => delays = value.rememberIn(delays, file),
  );
  @override
  late final picture = PlaybackPicture(
    streaming.status,
    titleId: () => streaming.item?.titleId,
  );
  @override
  late final sound = PlaybackSound(player, const SoundSettings(), null);
  @override
  late final subtitleRendering = SubtitleRendering(
    player,
    streaming.subtitles,
    direct: () => currentVideoCompatibility.resolve().isDirect,
  );
  @override
  final buffering = PlaybackBuffering();
  @override
  final events = PlaybackEvents();
  @override
  PlayerState get state => player.state;
  @override
  PlayerStream get stream => player.stream;
  @override
  VideoCompatibility currentVideoCompatibility = const VideoCompatibility()
      .normalized();
  @override
  Future<void> updateVideoCompatibility(VideoCompatibility config) async {
    currentVideoCompatibility = config;
    subtitleRendering.update();
  }

  @override
  VideoCompatibility preferredVideoCompatibility(VideoFormat? format) =>
      const VideoCompatibility().normalized();
  @override
  VideoFormat? get videoFormat => null;
  @override
  Future<VideoDecoderMode?> activeVideoDecoder() async => null;
  @override
  bool get usingVideoFallback => false;
  @override
  bool get supportsFrameCapture => true;
  @override
  int get seekGeneration => seeks.length;
  @override
  Future<void> silence() async {}
  @override
  Future<void> setVolume(double level) => player.setVolume(level);
  @override
  Future<void> setRate(double speed) => player.setRate(speed);
  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    playback.moveTo(position);
  }

  @override
  Future<void> dispose() async {
    cacheRanges.dispose();
    intent.dispose();
    delay.dispose();
    picture.dispose();
    sound.dispose();
    subtitleRendering.dispose().ignore();
    streaming.dispose();
    previews.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TvStreaming extends TorrentPlayback {
  TvStreaming(Player player)
    : super(
        player: player,
        engine: FakeStreamingEngine(),
        configFor: (_) async =>
            TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
        fetchMetadata: (_, _) async => Uint8List(0),
        find: (_, _) async => throw StateError('unused'),
        outputReady: () async {},
      );

  @override
  PlaybackItem? item;
}
