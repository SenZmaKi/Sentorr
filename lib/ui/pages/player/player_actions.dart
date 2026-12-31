import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../../../player/engine.dart';
import '../../../player/playback_speed.dart';
import '../../../player/picture.dart';
import '../../../settings/picture_settings.dart';
import '../../../settings/playback_preferences.dart';
import '../../../player/stream/audio_tracks.dart';
import '../../../player/stream/subtitle_store.dart';
import '../../../player/stream/subtitles.dart';
import '../../../player/sound.dart';
import '../../../player/track_delay.dart';
import '../../../player/session.dart';
import '../../../player/models.dart';
import '../../../torrents/resolution_models.dart';
import '../../shared/picture_in_picture.dart';
import '../../shared/player_view.dart';
import '../../shared/screen_rotation.dart';
import '../../shared/window_manager.dart';
import 'player_ui.dart';
import 'player_screenshot.dart';
import 'shortcuts_dialog.dart';
import 'subtitle_picker.dart';

final _log = Logger('sentorr.player.actions');

/// Every viewer command, shared by buttons, shortcuts and gestures so each
/// path behaves and acknowledges the same way.
class PlayerActions {
  PlayerActions({
    required this.engine,
    required this.session,
    required this.ui,
    required this.view,
  });

  static const seekStep = Duration(seconds: 10);
  static const nudgeStep = Duration(seconds: 5);

  final PlaybackEngine engine;
  final PlayerSessionNotifier session;
  final PlayerUi ui;
  final PlayerViewNotifier view;

  late final _screenshot = PlayerScreenshot(engine.player, session, ui);

  Future<void> takeScreenshot(BuildContext context) async {
    if (!engine.supportsFrameCapture) {
      _log.info('Screenshot unavailable with current video output');
      ui.flash(
        PlayerFeedback(
          Icons.info_outline_rounded,
          label: 'Screenshots unavailable with current video output',
        ),
      );
      return;
    }
    await _screenshot.capture(() => context.mounted);
  }

  Player get _player => engine.player;
  PlaybackSubtitles get captions => engine.streaming.subtitles;
  PlaybackAudio get audio => engine.streaming.audio;
  TrackDelay get delay => engine.delay;
  PlaybackPicture get picture => engine.picture;

  /// Whether the decoder in use lets mpv deinterlace.
  bool get canDeinterlace =>
      engine.currentVideoCompatibility.resolve().canDeinterlace;
  PlaybackSound get sound => engine.sound;

  void togglePlay({bool acknowledge = true}) {
    final playing = engine.intent.playing;
    // Replay from the end rather than resuming a finished item.
    if (!playing && _player.state.completed) {
      unawaited(engine.seek(Duration.zero));
    }
    unawaited(engine.intent.toggle());
    if (acknowledge) {
      ui.flash(
        PlayerFeedback(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        ),
      );
    }
  }

  void seekBy(Duration delta) {
    unawaited(engine.seekBy(delta));
    final seconds = delta.inSeconds;
    ui.flash(
      PlayerFeedback(
        seconds < 0 ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded,
        label: '${seconds < 0 ? '−' : '+'}${seconds.abs()} s',
        side: seconds < 0 ? -1 : 1,
      ),
    );
  }

  /// Number keys: jump to tenths of the runtime.
  void seekToFraction(double fraction) {
    final duration = _player.state.duration;
    if (duration <= Duration.zero) return;
    unawaited(engine.seek(duration * fraction.clamp(0, 1)));
  }

  /// Volume is a percentage, up to 200%.
  void setVolume(double volume, {bool acknowledge = false}) {
    unawaited(engine.setVolume(volume));
    if (acknowledge) _flashVolume(volume);
  }

  void nudgeVolume(double delta) {
    final next = (_player.state.volume + delta)
        .clamp(0, PlaybackPreferences.maxVolume)
        .toDouble();
    setVolume(next, acknowledge: true);
  }

  void toggleMute() => _flashVolume(engine.volume.toggleMute());

  void setRate(double rate) {
    unawaited(engine.setRate(rate));
    ui.flash(PlayerFeedback(Icons.speed_rounded, label: rateLabel(rate)));
  }

  /// Moves between presets, from in between them to the nearest that way.
  void stepRate(int direction) =>
      setRate(PlaybackSpeed.preset(_player.state.rate, direction));

  void setPictureSize(PictureSize size) {
    picture.setSize(size);
    ui.flash(PlayerFeedback(pictureSizeIcon(size), label: size.label));
  }

  void cyclePictureSize() => setPictureSize(picture.size.next);

  /// , and . step one frame, only while paused as on YouTube.
  void stepFrame({required bool forward}) {
    if (_player.state.playing) return;
    unawaited(engine.stepFrame(forward: forward));
  }

  /// Captions on with the first real track, or off.
  void toggleSubtitles() {
    final captions = this.captions;
    if (!captions.enabled &&
        !captions.available &&
        engine.streaming.status.value?.starting != true) {
      ui.flash(
        PlayerFeedback(
          Icons.closed_caption_disabled_outlined,
          label: 'No captions',
        ),
      );
      return;
    }
    captions.toggle();
    ui.flash(
      PlayerFeedback(
        captions.enabled
            ? Icons.closed_caption_rounded
            : Icons.closed_caption_off_outlined,
        label: captions.enabled
            ? 'Captions ${captions.status.toLowerCase()}'
            : 'Captions off',
      ),
    );
  }

  late final _subtitlePicker = SubtitlePicker(captions, session, ui);

  /// Asks for a subtitle file on this device, and shows it.
  Future<void> loadSubtitles(SubtitleStore store) async {
    final pip = PictureInPicture.instance;
    // Older Android takes the picker opening for the viewer leaving.
    unawaited(pip.sync(null));
    await _subtitlePicker.choose(store);
    final queue = session.queue;
    if (queue == null) return;
    unawaited(
      pip.sync(
        PipControls(
          playing: engine.intent.playing,
          hasNext: queue.next != null,
        ),
      ),
    );
  }

  Future<void> toggleFullscreen() async {
    final window = WindowManager.getInstance();
    await window.toggleFullScreen();
    ui.fullscreen = await window.isFullScreen;
  }

  /// Phones: turns the screen from [current] to the other orientation.
  void rotate(Orientation current) => unawaited(ScreenRotation.rotate(current));

  /// Opens the torrent picker; a pending automatic switch waits for the
  /// viewer's choice.
  void chooseTorrent() {
    engine.streaming.hold();
    if (ui.panel != PlayerPanel.torrents) ui.toggle(PlayerPanel.torrents);
  }

  void toggleTorrents() =>
      ui.panel == PlayerPanel.torrents ? ui.closePanel() : chooseTorrent();

  /// Streams the current item from [torrent], one of [options], instead.
  void switchTorrent(TorrentCandidate torrent, {TorrentResolution? options}) {
    final item = session.queue?.current;
    if (item == null) return;
    session.chooseTorrent(item.id, torrent, options: options);
    ui.closePanel();
    unawaited(engine.streaming.switchTo(torrent, options: options));
  }

  /// Lists the keyboard shortcuts, holding playback while they are read.
  Future<void> showShortcuts(BuildContext context) async {
    final resume = _player.state.playing;
    if (resume) unawaited(_player.pause());
    final shown = showPlayerShortcuts(context);
    ui.closePanel();
    await shown;
    if (resume) unawaited(engine.intent.resume());
  }

  /// The viewer's own move to another item plays it, even from a pause.
  void next() {
    engine.intent.wanted = true;
    session.next();
  }

  void jump(int index) {
    engine.intent.wanted = true;
    session.jump(index);
  }

  /// Moves the queue to [item], wherever it is in it by now.
  void play(PlaybackItem item) {
    final index = session.queue?.items.indexWhere((i) => i.id == item.id) ?? -1;
    if (index >= 0) jump(index);
  }

  /// Restarts the current item when past its opening, else goes back one.
  void previous() {
    if (engine.pastStart || session.queue?.previous == null) {
      unawaited(engine.seek(Duration.zero));
    } else {
      engine.intent.wanted = true;
      session.previous();
    }
  }

  /// Escape and Back: close a panel, leave full screen, then dock the
  /// player in the corner so the app can be browsed while it plays.
  Future<void> back() async {
    if (ui.panel != PlayerPanel.none) return ui.closePanel();
    if (ui.statsVisible) return ui.toggleStats();
    if (ui.fullscreen) return toggleFullscreen();
    await minimize();
  }

  /// The system's Back, such as a phone's gesture: up a settings page first.
  Future<void> systemBack() async {
    if (!ui.settingsBack()) await back();
  }

  /// Docks the player; a full-screen window is restored first, since a
  /// corner card over a full-screen app is not browsing.
  Future<void> minimize() async {
    ui.closePanel();
    unawaited(ScreenRotation.release());
    if (ui.fullscreen) await toggleFullscreen();
    view.minimize();
  }

  void expand() => view.expand();

  Future<void> popOut() async {
    ui.closePanel();
    if (await view.popOut()) {
      ui.fullscreen = false;
      return;
    }
    ui.flash(
      PlayerFeedback(
        Icons.picture_in_picture_alt_rounded,
        label: 'Couldn’t pop out here',
      ),
    );
    // A refusal can come after the window already left full screen.
    if (ui.fullscreen) {
      ui.fullscreen = await WindowManager.getInstance().isFullScreen;
    }
  }

  Future<void> close() async {
    // Muted, not paused: the controls would flip to "play" while the
    // player fades out, and closing stops it.
    unawaited(engine.silence());
    unawaited(ScreenRotation.release());
    if (ui.fullscreen) await toggleFullscreen();
    session.close();
  }

  void _flashVolume(double volume) =>
      ui.flash(PlayerFeedback(volumeIcon(volume), label: '${volume.round()}%'));
}

IconData pictureSizeIcon(PictureSize size) => switch (size) {
  PictureSize.fit => Icons.fit_screen_outlined,
  PictureSize.fill => Icons.crop_rounded,
  PictureSize.stretch => Icons.open_in_full_rounded,
};

IconData volumeIcon(double volume) => volume <= 0
    ? Icons.volume_off_rounded
    : volume < 50
    ? Icons.volume_down_rounded
    : Icons.volume_up_rounded;

String rateLabel(double rate) =>
    PlaybackSpeed.same(rate, 1) ? 'Normal' : PlaybackSpeed.label(rate);
