import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cache_ranges.dart';
import 'engine.dart';
import 'playback_tracks.dart';
import 'session.dart';
import 'stream/stream_status.dart';

export 'local_controls.dart'
    show
        localControlsProvider,
        openLocalControlsProvider,
        playbackControlsProvider;
export 'playback_tracks.dart';

/// Playback as its viewer controls and sees it, wherever the picture is.
/// The player's controls need nothing else, so they work the same on
/// playback in this app and on another device's.
///
/// Values are for drawing and never awaited, so each is always at hand. A
/// command shows in them at once, and is corrected later if it was refused.
/// [position] moves between commands without being told: one far away works it
/// out from where playback was, when, and how fast it runs.
abstract class PlaybackControls {
  /// What there is only where the picture is; null when that is elsewhere.
  LocalPlayback? get local => null;

  /// What is open and its queue; null once closed. Which torrents and files
  /// were chosen for it is only told where the picture is.
  ValueListenable<PlayerSession?> get session;

  /// How getting the item's bytes stands. Only [StreamStatus.stage] and
  /// [StreamStatus.problem] are always told.
  ValueListenable<StreamStatus?> get status;

  /// What a play button shows: whether playback runs, or will once loaded.
  ValueListenable<bool> get playing;

  /// Whether media is open and not paused. Unlike [playing], false while the
  /// first of it is still on its way.
  ValueListenable<bool> get running;

  /// Waiting for bytes or a seek, which a pause is not.
  ValueListenable<bool> get buffering;
  ValueListenable<bool> get completed;
  ValueListenable<Duration> get position;
  ValueListenable<Duration> get duration;

  /// The stretches that play without waiting, as fractions of [duration].
  ValueListenable<List<TimelineSpan>> get buffered;
  ValueListenable<double> get speed;

  /// A percentage of the original level, up to 200%.
  ValueListenable<double> get volume;
  ValueListenable<PlaybackTracks> get tracks;
  ValueListenable<PlaybackCaptions> get captions;
  ValueListenable<PlaybackDelays> get delays;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> setVolume(double volume);

  /// Mutes, or restores the level from before; the level it goes to, which
  /// only the player remembers.
  Future<double> toggleMute();

  /// By [MediaTrack.id].
  void chooseAudio(String id);

  /// By [CaptionTrack.id]; also turns captions on.
  void chooseCaptions(String id);
  void setCaptions(bool on);
  void setAudioDelay(Duration delay);
  void setCaptionDelay(Duration delay);

  /// Plays the next item, or once it is known when it is still being fetched.
  void next();

  /// Plays the item at [index] in the queue.
  void jump(int index);

  /// Opens what failed again.
  void retry();

  /// Looks again for what follows, without restarting what plays.
  void retryNext();

  /// Stops playback, wherever it is.
  void close();

  Future<void> toggle() => playing.value ? pause() : play();

  Future<void> seekBy(Duration delta) {
    final target = position.value + delta, end = duration.value;
    return seek(
      target < Duration.zero
          ? Duration.zero
          : (end > Duration.zero && target > end ? end : target),
    );
  }

  /// Past the opening seconds, where [previous] restarts the item.
  bool get pastStart => position.value > const Duration(seconds: 3);

  /// Restarts the current item when past its opening, else goes back one.
  void previous() {
    final queue = session.value?.queue;
    if (pastStart || queue?.previous == null) {
      unawaited(seek(Duration.zero));
    } else {
      jump(queue!.index - 1);
    }
  }
}

/// The player behind [PlaybackControls] when it is in this app. Whatever the
/// UI does with this is left out when the picture is on another device.
class LocalPlayback {
  const LocalPlayback(this.engine, this.session);

  final PlaybackEngine engine;
  final PlayerSessionNotifier session;
}
