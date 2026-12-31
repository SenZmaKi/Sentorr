import 'dart:async';

import 'package:flutter/material.dart';

import '../../../player/linked/linked_controls.dart';
import '../../../player/models.dart';
import '../../../player/playback_controls.dart';
import '../../../player/playback_speed.dart';
import '../../../settings/playback_preferences.dart';
import '../../shared/player_view.dart';
import '../../shared/screen_rotation.dart';
import '../../shared/window_manager.dart';
import 'local_actions.dart';
import 'player_ui.dart';
import 'shortcuts_dialog.dart';

/// Every viewer command, shared by buttons, shortcuts and gestures so each
/// path behaves and acknowledges the same way.
class PlayerActions {
  PlayerActions({required this.controls, required this.ui, required this.view});

  static const seekStep = Duration(seconds: 10);
  static const nudgeStep = Duration(seconds: 5);

  final PlaybackControls controls;
  final PlayerUi ui;
  final PlayerViewNotifier view;

  /// What can only be done where the picture is; null when it is elsewhere.
  late final LocalPlayerActions? local = switch (controls.local) {
    final playback? => LocalPlayerActions(playback, ui),
    null => null,
  };

  /// What there is only for playback on another device.
  late final LinkedPlaybackControls? linked = switch (controls) {
    final LinkedPlaybackControls linked => linked,
    _ => null,
  };

  /// The device it plays on, by name; null when that is this one.
  String? get elsewhere =>
      local != null ? null : linked?.device.value.name ?? 'the other device';

  void togglePlay({bool acknowledge = true}) {
    final playing = controls.playing.value;
    // Replay from the end rather than resuming a finished item.
    if (!playing && controls.completed.value) {
      unawaited(controls.seek(Duration.zero));
    }
    unawaited(controls.toggle());
    if (acknowledge) {
      ui.flash(
        PlayerFeedback(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        ),
      );
    }
  }

  void seekBy(Duration delta) {
    unawaited(controls.seekBy(delta));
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
    final duration = controls.duration.value;
    if (duration <= Duration.zero) return;
    unawaited(controls.seek(duration * fraction.clamp(0, 1)));
  }

  /// Volume is a percentage, up to 200%.
  void setVolume(double volume, {bool acknowledge = false}) {
    unawaited(controls.setVolume(volume));
    if (acknowledge) _flashVolume(volume);
  }

  void nudgeVolume(double delta) {
    final next = (controls.volume.value + delta)
        .clamp(0, PlaybackPreferences.maxVolume)
        .toDouble();
    setVolume(next, acknowledge: true);
  }

  void toggleMute() => unawaited(controls.toggleMute().then(_flashVolume));

  void setRate(double rate) {
    unawaited(controls.setSpeed(rate));
    ui.flash(PlayerFeedback(Icons.speed_rounded, label: rateLabel(rate)));
  }

  /// Moves between presets, from in between them to the nearest that way.
  void stepRate(int direction) =>
      setRate(PlaybackSpeed.preset(controls.speed.value, direction));

  /// Captions on with the first real track, or off.
  void toggleSubtitles() {
    final before = controls.captions.value;
    if (!before.enabled &&
        !before.available &&
        controls.status.value?.starting != true) {
      ui.flash(
        PlayerFeedback(
          Icons.closed_caption_disabled_outlined,
          label: 'No captions',
        ),
      );
      return;
    }
    controls.setCaptions(!before.enabled);
    final captions = controls.captions.value;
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

  /// Only a picture is worth the whole screen.
  Future<void> toggleFullscreen() async {
    if (local == null) return;
    final window = WindowManager.getInstance();
    await window.toggleFullScreen();
    ui.fullscreen = await window.isFullScreen;
  }

  /// Phones: turns the screen from [current] to the other orientation.
  void rotate(Orientation current) => unawaited(ScreenRotation.rotate(current));

  /// Lists the keyboard shortcuts, holding the picture they cover.
  Future<void> showShortcuts(BuildContext context) async {
    final held = local?.hold() ?? false;
    final shown = showPlayerShortcuts(context, elsewhere: local == null);
    ui.closePanel();
    await shown;
    if (held) local!.release();
  }

  void next() => controls.next();
  void jump(int index) => controls.jump(index);
  void previous() => controls.previous();

  /// Moves the queue to [item], wherever it is in it by now.
  void play(PlaybackItem item) {
    final items = controls.session.value?.queue?.items;
    final index = items?.indexWhere((i) => i.id == item.id) ?? -1;
    if (index >= 0) jump(index);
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
    if (local == null) return;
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

  /// Leaves the player for the app. Playback here ends with it, as a
  /// television docks nothing; elsewhere it plays on.
  Future<void> leave() async {
    final linked = this.linked;
    if (linked == null) return close();
    if (!ui.remote) return minimize();
    linked.dismiss();
  }

  /// Ends playback, wherever it is.
  Future<void> close() async {
    local?.silence();
    unawaited(ScreenRotation.release());
    if (ui.fullscreen) await toggleFullscreen();
    controls.close();
  }

  void _flashVolume(double volume) =>
      ui.flash(PlayerFeedback(volumeIcon(volume), label: '${volume.round()}%'));
}

IconData volumeIcon(double volume) => volume <= 0
    ? Icons.volume_off_rounded
    : volume < 50
    ? Icons.volume_down_rounded
    : Icons.volume_up_rounded;

String rateLabel(double rate) =>
    PlaybackSpeed.same(rate, 1) ? 'Normal' : PlaybackSpeed.label(rate);
