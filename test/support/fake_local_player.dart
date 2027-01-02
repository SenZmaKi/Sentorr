import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/picture.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/player/stream/audio_tracks.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/player/subtitle_rendering.dart';
import 'package:sentorr/player/track_delay.dart';
import 'package:sentorr/settings/sound_settings.dart';

/// Real controls over [captions] and their player, for the settings menu.
LocalPlaybackControls captionControls(PlaybackSubtitles captions) =>
    LocalPlaybackControls(_Engine(captions), PlayerSessionNotifier());

class _Engine implements PlaybackEngine {
  _Engine(PlaybackSubtitles captions) : streaming = _Streaming(captions);

  @override
  final _Streaming streaming;
  @override
  Player get player => streaming.subtitles.player;
  @override
  late final delay = TrackDelay(player, streaming.status);
  @override
  late final picture = PlaybackPicture(streaming.status, titleId: () => null);
  @override
  late final sound = PlaybackSound(player, const SoundSettings(), null);
  @override
  late final subtitleRendering = SubtitleRendering(
    player,
    streaming.subtitles,
    direct: () => false,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Streaming implements TorrentPlayback {
  _Streaming(this.subtitles);

  @override
  final PlaybackSubtitles subtitles;
  @override
  late final audio = PlaybackAudio(
    subtitles.player,
    preferredLanguage: () => '',
  );
  @override
  final status = ValueNotifier<StreamStatus?>(null);
  @override
  PlaybackItem? item;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
