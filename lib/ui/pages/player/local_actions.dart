import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';

import '../../../player/engine.dart';
import '../../../player/picture.dart';
import '../../../player/playback_controls.dart';
import '../../../player/preview/controller.dart';
import '../../../player/session.dart';
import '../../../player/sound.dart';
import '../../../player/stream/subtitle_store.dart';
import '../../../settings/picture_settings.dart';
import '../../../settings/video_compatibility.dart';
import '../../../torrents/resolution_models.dart';
import '../../shared/picture_in_picture.dart';
import 'player_screenshot.dart';
import 'player_ui.dart';
import 'subtitle_picker.dart';

final _log = Logger('sentorr.player.actions');

/// The viewer commands that need the picture, or the file behind it, in this
/// app. A player for playback on another device has none of them.
class LocalPlayerActions {
  LocalPlayerActions(LocalPlayback playback, this.ui)
    : engine = playback.engine,
      _session = playback.session;

  final PlaybackEngine engine;
  final PlayerUi ui;
  final PlayerSessionNotifier _session;

  PlaybackPicture get picture => engine.picture;
  PlaybackSound get sound => engine.sound;
  PreviewController get previews => engine.previews;

  /// Whether the decoder in use lets mpv deinterlace.
  bool get canDeinterlace =>
      engine.currentVideoCompatibility.resolve().canDeinterlace;

  late final _screenshot = PlayerScreenshot(engine.player, _session, ui);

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

  void setPictureSize(PictureSize size) {
    picture.setSize(size);
    ui.flash(PlayerFeedback(pictureSizeIcon(size), label: size.label));
  }

  void cyclePictureSize() => setPictureSize(picture.size.next);

  /// , and . step one frame, only while paused as on YouTube.
  void stepFrame({required bool forward}) {
    if (engine.state.playing) return;
    unawaited(engine.stepFrame(forward: forward));
  }

  /// Plays the open video through the GPU, which can show picture subtitles.
  /// Not remembered: the next video goes back to the viewer's choice.
  Future<void> useGpuForSubtitles() async {
    try {
      await engine.updateVideoCompatibility(
        engine.currentVideoCompatibility.copyWith(
          renderer: VideoRendererMode.gpu,
        ),
      );
    } on Object catch (error, stack) {
      _log.warning('Could not use GPU for subtitles', error, stack);
      ui.closePanel();
      ui.flash(
        PlayerFeedback(
          Icons.error_outline_rounded,
          label: 'Couldn’t switch to GPU',
        ),
      );
    }
  }

  late final _subtitlePicker = SubtitlePicker(
    engine.streaming.subtitles,
    _session,
    ui,
  );

  /// Asks for a subtitle file on this device, and shows it.
  Future<void> loadSubtitles(SubtitleStore store) async {
    final pip = PictureInPicture.instance;
    // Older Android takes the picker opening for the viewer leaving.
    unawaited(pip.sync(null));
    await _subtitlePicker.choose(store);
    final queue = _session.queue;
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
    final item = _session.queue?.current;
    if (item == null) return;
    _session.chooseTorrent(item.id, torrent, options: options);
    ui.closePanel();
    unawaited(engine.streaming.switchTo(torrent, options: options));
  }

  void toggleStats() => ui.toggleStats();

  /// Pauses what plays without changing what the viewer wants, until
  /// [release]; whether anything did.
  bool hold() {
    final playing = engine.state.playing;
    if (playing) unawaited(engine.player.pause());
    return playing;
  }

  void release() => unawaited(engine.intent.resume());

  /// Muted, not paused: the controls would flip to "play" while the player
  /// fades out, and closing stops it.
  void silence() => unawaited(engine.silence());
}

IconData pictureSizeIcon(PictureSize size) => switch (size) {
  PictureSize.fit => Icons.fit_screen_outlined,
  PictureSize.fill => Icons.crop_rounded,
  PictureSize.stretch => Icons.open_in_full_rounded,
};
