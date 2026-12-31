import 'package:flutter/foundation.dart';
import 'package:sentorr/player/cache_ranges.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/stream_status.dart';

/// Playback on another device: values and commands, with no engine here.
class FakeControls extends PlaybackControls {
  FakeControls(PlayerSession session) : session = ValueNotifier(session);

  /// Every command, in the order it was given.
  final commands = <String>[];

  @override
  final ValueNotifier<PlayerSession?> session;
  @override
  final ValueNotifier<StreamStatus?> status = ValueNotifier<StreamStatus?>(
    const StreamStatus(stage: StreamStage.streaming),
  );
  @override
  final ValueNotifier<bool> playing = ValueNotifier(true);
  @override
  ValueListenable<bool> get running => playing;
  @override
  final ValueNotifier<bool> buffering = ValueNotifier(false);
  @override
  final ValueNotifier<bool> completed = ValueNotifier(false);
  @override
  final ValueNotifier<Duration> position = ValueNotifier(
    const Duration(minutes: 10),
  );
  @override
  final ValueNotifier<Duration> duration = ValueNotifier(
    const Duration(minutes: 40),
  );
  @override
  final ValueNotifier<List<TimelineSpan>> buffered =
      ValueNotifier<List<TimelineSpan>>(const []);
  @override
  final ValueNotifier<double> speed = ValueNotifier(1.0);
  @override
  final ValueNotifier<double> volume = ValueNotifier(100.0);
  @override
  final ValueNotifier<PlaybackTracks> tracks = ValueNotifier(
    const PlaybackTracks(),
  );
  @override
  final ValueNotifier<PlaybackCaptions> captions = ValueNotifier(
    const PlaybackCaptions(),
  );
  @override
  final ValueNotifier<PlaybackDelays> delays = ValueNotifier<PlaybackDelays>((
    audio: Duration.zero,
    captions: Duration.zero,
    remembered: false,
  ));

  @override
  Future<void> play() async {
    commands.add('play');
    playing.value = true;
  }

  @override
  Future<void> pause() async {
    commands.add('pause');
    playing.value = false;
  }

  @override
  Future<void> seek(Duration position) async {
    commands.add('seek ${position.inSeconds}');
    this.position.value = position;
  }

  @override
  Future<void> setSpeed(double speed) async {
    commands.add('speed $speed');
    this.speed.value = speed;
  }

  @override
  Future<void> setVolume(double volume) async {
    commands.add('volume ${volume.round()}');
    this.volume.value = volume;
  }

  @override
  Future<double> toggleMute() async {
    commands.add('mute');
    return volume.value = volume.value > 0 ? 0 : 100;
  }

  @override
  void chooseAudio(String id) => commands.add('audio $id');
  @override
  void chooseCaptions(String id) {
    commands.add('captions $id');
    captions.value = PlaybackCaptions(
      enabled: true,
      tracks: captions.value.tracks,
      fileId: id,
    );
  }

  @override
  void setCaptions(bool on) {
    commands.add('captions ${on ? 'on' : 'off'}');
    captions.value = PlaybackCaptions(
      enabled: on,
      tracks: captions.value.tracks,
      fileId: captions.value.fileId,
    );
  }

  @override
  void setAudioDelay(Duration delay) =>
      commands.add('audio delay ${delay.inMilliseconds}');
  @override
  void setCaptionDelay(Duration delay) =>
      commands.add('caption delay ${delay.inMilliseconds}');

  @override
  void next() {
    commands.add('next');
    _at(session.value!.queue!.index + 1);
  }

  @override
  void jump(int index) {
    commands.add('jump $index');
    _at(index);
  }

  void _at(int index) => session.value = session.value!.copyWith(
    queue: session.value!.queue!.at(index),
  );

  @override
  void retry() => commands.add('retry');
  @override
  void retryNext() => commands.add('retry next');
  @override
  void close() {
    commands.add('close');
    session.value = null;
  }
}
