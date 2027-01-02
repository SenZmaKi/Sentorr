import '../../../skip/models.dart';

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../shared/theme/theme.dart';
import 'credits_countdown.dart';

/// A floating panel over the video; one at a time.
enum PlayerPanel { none, settings, queue, torrents, reviews }

/// A page of player settings and the one it opens from, where Back leads.
enum PlayerSettingsPage {
  root(null, 'Settings'),
  picture(root, 'Picture'),
  aspect(picture, 'Aspect ratio'),
  deinterlacing(picture, 'Deinterlacing'),
  compatibility(picture, 'Video compatibility'),
  audio(root, 'Audio'),
  volume(audio, 'Volume'),
  audioOptions(audio, 'Sound options'),
  channels(audioOptions, 'Channels'),
  outputDevice(audioOptions, 'Output device'),
  subtitles(root, 'Subtitles'),
  subtitleOptions(subtitles, 'Subtitle options'),
  speed(root, 'Playback speed'),
  sleep(root, 'Sleep timer');

  const PlayerSettingsPage(this.parent, this.title);

  final PlayerSettingsPage? parent;
  final String title;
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
  PlayerUi({this.remote = false});

  /// Driven by a TV remote: the picture always fills the screen, and what
  /// shows is what the viewer called up or can press Back on.
  bool remote;

  /// Settings open as a small card rather than a panel of full height.
  bool get smallSettings => !fullscreen && !remote;
  bool get settingsPopup => panel == PlayerPanel.settings && smallSettings;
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

  /// There is no picture for the controls to be in the way of.
  bool pinned = false;

  bool _playing = false;
  bool _hovering = false;
  bool _fullscreen = false;
  bool _upNextDismissed = false;
  final _skipsHandled = <(SegmentKind, Duration?)>{};
  final credits = CreditsCountdown();
  PlayerPanel _panel = PlayerPanel.none;
  PlayerFeedback? _feedback;

  /// Space the deck takes from the bottom edge, as it last measured.
  double get deckExtent => _deckExtent;
  double _deckExtent = 200;
  set deckExtent(double value) {
    if ((value - _deckExtent).abs() < 1) return;
    _deckExtent = value;
    notifyListeners();
  }

  /// Chrome is pinned while paused, pointed at, or a panel is open.
  bool get controlsVisible =>
      _panel != PlayerPanel.none ||
      pinned ||
      !_putAway && (_awake || !_playing || _hovering);
  PlayerPanel get panel => _panel;
  bool get fullscreen => _fullscreen;
  PlayerFeedback? get feedback => _feedback;

  /// The viewer waved away the near-end Up next card for this item.
  bool get upNextDismissed => _upNextDismissed;

  /// This item's [kind] was skipped, or the viewer chose to watch it. Credits
  /// can roll more than once, so each roll is told apart by where it leads [to].
  bool skipHandled(SegmentKind kind, {Duration? to}) =>
      _skipsHandled.contains((kind, to));

  /// With a remote, how long controls stay after the last press. Every press
  /// counts, and Back puts them away, so there is no need for longer.
  static const idleRemote = Duration(seconds: 6);

  /// Any pointer or key activity shows chrome and restarts the idle timer.
  /// [briefly], they are only seen in passing, even with one focused.
  void wake({bool briefly = false}) {
    _idle?.cancel();
    _idle = Timer(
      !_barsFocused || briefly
          ? PlayerMetrics.idle
          : remote
          ? idleRemote
          : PlayerMetrics.idleFocused,
      () {
        if (inUse?.call() ?? false) return wake();
        _awake = false;
        notifyListeners();
      },
    );
    if (!_awake || _putAway) {
      _awake = true;
      _putAway = false;
      notifyListeners();
    }
  }

  /// Whether something opened from the controls still needs them, such as a
  /// menu in front of the player.
  bool Function()? inUse;

  bool _putAway = false;

  /// Hides the controls until they are next called for, even while paused.
  void putAway() {
    _idle?.cancel();
    _awake = false;
    _putAway = true;
    notifyListeners();
  }

  bool _covered = false;

  /// With a remote: the end screen or a problem stands over the picture and
  /// has the viewer's presses, so the controls beneath step aside.
  bool get covered => _covered;
  set covered(bool value) {
    if (value == _covered) return;
    _covered = value;
    notifyListeners();
  }

  bool _barsFocused = false;

  /// Keyboard or remote focus is on a control, which hiding would lose.
  set barsFocused(bool value) {
    if (value == _barsFocused) return;
    _barsFocused = value;
    // Focus leaves hidden bars; only the viewer moving it is activity.
    if (_awake) wake();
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

  /// Steps from a settings page to the one it opened from. False when none
  /// is open, or there is nowhere further up.
  bool settingsBack() {
    final parent = _settingsPage.parent;
    if (_panel != PlayerPanel.settings || parent == null) return false;
    openSettings(parent);
    return true;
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

  void handleSkip(SegmentKind kind, {Duration? to}) {
    if (_skipsHandled.add((kind, to))) notifyListeners();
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
