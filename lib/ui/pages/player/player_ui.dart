import '../../../skip/models.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/theme/theme.dart';
import 'credits_countdown.dart';

/// How the video frame fits the screen on TV.
enum VideoAspectMode {
  /// Default: preserves the video's native aspect ratio with letterbox bars.
  original('Original', BoxFit.contain, Icons.aspect_ratio_rounded),

  /// Scales proportionally until black bars disappear, cropping excess edges.
  zoom('Zoom', BoxFit.cover, Icons.zoom_out_map_rounded),

  /// Stretches to fill the entire screen without cropping any part of the video.
  stretch('Fit to screen', BoxFit.fill, Icons.fit_screen_rounded);

  const VideoAspectMode(this.label, this.boxFit, this.icon);

  final String label;
  final BoxFit boxFit;
  final IconData icon;

  VideoAspectMode get next =>
      VideoAspectMode.values[(index + 1) % VideoAspectMode.values.length];
}

/// A floating panel over the video; one at a time.
enum PlayerPanel { none, settings, queue, torrents }

enum PlayerSettingsPage {
  root,
  speed,
  volume,
  audio,
  subtitles,
  sleep,
  decoder,
}

/// A brief acknowledgement in the middle of the picture, YouTube style:
/// a glyph and optional words that fade out on their own.
class PlayerFeedback {
  PlayerFeedback(this.icon, {this.label, this.side});

  final IconData icon;
  final String? label;

  /// Seeks acknowledge on the side they move toward (-1 back, 1 forward).
  final int? side;
}

/// Presentation state of the open player: whether chrome shows, which panel
/// is open, and transient feedback. Playback state stays in the engine.
class PlayerUi extends ChangeNotifier {
  bool get settingsPopup => panel == PlayerPanel.settings && !fullscreen;
  Timer? _idle;
  bool _awake = true;
  bool statsVisible = false;

  /// A stats recording is running or awaiting export; it outlives hiding
  /// the readout.
  bool statsRecording = false;

  void toggleStats() {
    statsVisible = !statsVisible;
    notifyListeners();
  }

  void setStatsRecording(bool value) {
    if (value == statsRecording) return;
    statsRecording = value;
    notifyListeners();
  }

  bool _playing = false;
  bool _hovering = false;
  bool _fullscreen = false;
  bool _upNextDismissed = false;
  final _skipsHandled = <SegmentKind>{};
  final credits = CreditsCountdown();
  PlayerPanel _panel = PlayerPanel.none;
  PlayerFeedback? _feedback;
  VideoAspectMode _aspectMode = VideoAspectMode.original;

  VideoAspectMode get aspectMode => _aspectMode;

  VideoAspectMode cycleAspectMode() {
    _aspectMode = _aspectMode.next;
    notifyListeners();
    return _aspectMode;
  }

  /// Volume to restore on unmute, 0–200%.
  double volumeBeforeMute = 100;

  /// Chrome is pinned while paused, pointed at, or a panel is open.
  bool get controlsVisible =>
      _awake || !_playing || _hovering || _panel != PlayerPanel.none;
  PlayerPanel get panel => _panel;
  bool get fullscreen => _fullscreen;
  PlayerFeedback? get feedback => _feedback;

  /// The viewer waved away the near-end Up next card for this item.
  bool get upNextDismissed => _upNextDismissed;

  /// This item's [kind] was skipped, or the viewer chose to watch it.
  bool skipHandled(SegmentKind kind) => _skipsHandled.contains(kind);

  /// Any pointer or key activity shows chrome and restarts the idle timer.
  void wake() {
    _idle?.cancel();
    _idle = Timer(PlayerMetrics.idle, () {
      _awake = false;
      notifyListeners();
    });
    if (!_awake) {
      _awake = true;
      notifyListeners();
    }
  }

  set playing(bool value) {
    if (value == _playing) return;
    _playing = value;
    if (value) wake();
    notifyListeners();
  }

  set hovering(bool value) {
    if (value == _hovering) return;
    _hovering = value;
    // Leaving the bar restarts the countdown rather than hiding at once.
    if (!value) wake();
    notifyListeners();
  }

  set fullscreen(bool value) {
    if (value == _fullscreen) return;
    _fullscreen = value;
    notifyListeners();
  }

  PlayerSettingsPage _settingsPage = PlayerSettingsPage.root;
  PlayerSettingsPage get settingsPage => _settingsPage;

  void openSettings(PlayerSettingsPage page) {
    _settingsPage = page;
    _panel = PlayerPanel.settings;
    notifyListeners();
  }

  void toggle(PlayerPanel panel) {
    if (panel == PlayerPanel.settings) _settingsPage = PlayerSettingsPage.root;
    _panel = _panel == panel ? PlayerPanel.none : panel;
    if (_panel == PlayerPanel.none) wake();
    notifyListeners();
  }

  void closePanel() {
    if (_panel == PlayerPanel.none) return;
    _panel = PlayerPanel.none;
    wake();
    notifyListeners();
  }

  void flash(PlayerFeedback feedback) {
    _feedback = feedback;
    notifyListeners();
  }

  void dismissUpNext() {
    _upNextDismissed = true;
    notifyListeners();
  }

  void handleSkip(SegmentKind kind) {
    if (_skipsHandled.add(kind)) notifyListeners();
  }

  /// A new item starts: forget per-item choices.
  void itemChanged() {
    _upNextDismissed = false;
    _skipsHandled.clear();
    credits.reset();
    wake();
    notifyListeners();
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }
}

/// Hands [PlayerUi] to the controls beneath the player page.
class PlayerUiScope extends InheritedNotifier<PlayerUi> {
  const PlayerUiScope({super.key, required PlayerUi ui, required super.child})
    : super(notifier: ui);

  static PlayerUi of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerUiScope>()!.notifier!;

  /// For callbacks that must not rebuild on every change.
  static PlayerUi read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlayerUiScope>()!.notifier!;
}
