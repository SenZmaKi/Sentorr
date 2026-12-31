import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../settings/picture_settings.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'player_remote.dart';

/// YouTube's keyboard layout: k/space play, j/l ±10 s, arrows ±5 s and
/// volume, m mute, f full screen, c captions, Shift+N/P next and previous,
/// </> speed, ,/. a frame back or forward while paused, 0–9 jump to tenths,
/// i mini player, Esc back. q toggles the episodes panel and ? lists the
/// shortcuts. W fits, fills or stretches the picture, S opens settings,
/// Shift+S saves a screenshot, O pops out, and Shift+X stops and closes
/// playback.
class PlayerShortcuts extends StatelessWidget {
  const PlayerShortcuts({
    super.key,
    required this.actions,
    required this.focusNode,
    this.enabled = true,
    this.remote,
    required this.child,
  });

  final PlayerActions actions;
  final FocusNode focusNode;

  /// Off while docked: keys and focus belong to the app beneath, and to the
  /// card's own controls for a remote.
  final bool enabled;

  /// Answers a TV remote's keys, ahead of any keyboard's.
  final PlayerRemote? remote;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final remote = this.remote;
    if (remote == null) return _focus(enabled);
    // What stands over the picture has a remote's focus to itself.
    return ListenableBuilder(
      listenable: actions.ui,
      builder: (context, _) => _focus(
        enabled && actions.ui.panel == PlayerPanel.none && !actions.ui.covered,
      ),
    );
  }

  Widget _focus(bool focusable) => Focus(
    focusNode: focusNode,
    autofocus: focusable,
    canRequestFocus: focusable,
    // Never null: the node would keep its last handler.
    onKeyEvent: (node, event) =>
        enabled ? _handle(node.context!, event) : KeyEventResult.ignored,
    child: child,
  );

  KeyEventResult _handle(BuildContext context, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Leave system shortcuts (including macOS Command-Q) to the platform.
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final repeat = event is KeyRepeatEvent;
    final a = actions;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (remote?.key(event) case final result?) return result;
    a.ui.wake();
    bool run(void Function() f, {bool repeats = false}) {
      if (repeat && !repeats) return true;
      f();
      return true;
    }

    final digit = _digits.indexOf(key);
    final handled = switch (key) {
      _ when digit >= 0 && !shift => run(() => a.seekToFraction(digit / 10)),
      LogicalKeyboardKey.space || LogicalKeyboardKey.keyK => run(a.togglePlay),
      LogicalKeyboardKey.keyJ => run(
        () => a.seekBy(-PlayerActions.seekStep),
        repeats: true,
      ),
      LogicalKeyboardKey.keyL => run(
        () => a.seekBy(PlayerActions.seekStep),
        repeats: true,
      ),
      LogicalKeyboardKey.arrowLeft => run(
        () => a.seekBy(-PlayerActions.nudgeStep),
        repeats: true,
      ),
      LogicalKeyboardKey.arrowRight => run(
        () => a.seekBy(PlayerActions.nudgeStep),
        repeats: true,
      ),
      LogicalKeyboardKey.arrowUp => run(() => a.nudgeVolume(5), repeats: true),
      LogicalKeyboardKey.arrowDown => run(
        () => a.nudgeVolume(-5),
        repeats: true,
      ),
      LogicalKeyboardKey.keyS when shift => run(
        () => a.takeScreenshot(context),
      ),
      LogicalKeyboardKey.keyS => run(() => a.ui.toggle(PlayerPanel.settings)),
      LogicalKeyboardKey.keyR => run(
        () => a.ui.openSettings(PlayerSettingsPage.speed),
      ),
      LogicalKeyboardKey.keyA => run(
        () => a.ui.openSettings(PlayerSettingsPage.audio),
      ),
      LogicalKeyboardKey.keyV => run(
        () => a.ui.openSettings(PlayerSettingsPage.subtitles),
      ),
      LogicalKeyboardKey.keyZ => run(
        () => a.ui.openSettings(PlayerSettingsPage.sleep),
      ),
      LogicalKeyboardKey.keyO => run(a.popOut),
      LogicalKeyboardKey.keyX when shift => run(a.close),
      LogicalKeyboardKey.keyM => run(a.toggleMute),
      LogicalKeyboardKey.keyF => run(a.toggleFullscreen),
      LogicalKeyboardKey.keyW => run(a.cyclePictureSize),
      LogicalKeyboardKey.keyC => run(a.toggleSubtitles),
      LogicalKeyboardKey.keyQ => run(() => a.ui.toggle(PlayerPanel.queue)),
      LogicalKeyboardKey.keyD => run(a.ui.toggleStats),
      LogicalKeyboardKey.keyT => run(a.toggleTorrents),
      LogicalKeyboardKey.keyI => run(a.minimize),
      LogicalKeyboardKey.keyN when shift => run(a.next),
      LogicalKeyboardKey.keyP when shift => run(a.previous),
      LogicalKeyboardKey.period when shift => run(() => a.stepRate(1)),
      LogicalKeyboardKey.comma when shift => run(() => a.stepRate(-1)),
      LogicalKeyboardKey.period => run(
        () => a.stepFrame(forward: true),
        repeats: true,
      ),
      LogicalKeyboardKey.comma => run(
        () => a.stepFrame(forward: false),
        repeats: true,
      ),
      LogicalKeyboardKey.greater => run(() => a.stepRate(1)),
      LogicalKeyboardKey.less => run(() => a.stepRate(-1)),
      LogicalKeyboardKey.question => run(() => a.showShortcuts(context)),
      LogicalKeyboardKey.slash when shift => run(
        () => a.showShortcuts(context),
      ),
      LogicalKeyboardKey.escape => run(remote?.back ?? a.back),
      _ => false,
    };
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  static const _digits = [
    LogicalKeyboardKey.digit0,
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];
}

/// Pointer input on the picture itself. Mouse: click plays or pauses at
/// once, and a double click also toggles full screen (undoing the first
/// click's toggle, as YouTube does). Touch: a tap shows hidden chrome, and
/// on shown chrome plays or pauses once no second tap follows; a double tap
/// on either half seeks 10 s that way, and taps that keep coming seek on.
/// Pinching out fills the screen with the picture, and in fits it again.
class StageGestures extends StatefulWidget {
  const StageGestures({super.key, required this.actions, required this.child});

  final PlayerActions actions;
  final Widget child;

  @override
  State<StageGestures> createState() => _StageGesturesState();
}

class _StageGesturesState extends State<StageGestures> {
  static const _doubleTap = Duration(milliseconds: 300);
  DateTime? _lastTap;

  /// A touch play/pause waiting out the double-tap window.
  Timer? _pendingToggle;

  /// When the last double-tap seek landed: taps that keep coming seek on.
  DateTime? _lastSeek;

  /// How far fingers spread or close before a pinch counts.
  static const _pinchOut = 1.15, _pinchIn = 1 / _pinchOut;

  /// This pinch has been answered; it does so once.
  bool _pinched = false;

  void _pinch(ScaleUpdateDetails d) {
    if (_pinched || d.pointerCount < 2) return;
    if (d.scale > _pinchIn && d.scale < _pinchOut) return;
    _pinched = true;
    widget.actions.setPictureSize(
      d.scale > 1 ? PictureSize.fill : PictureSize.fit,
    );
  }

  @override
  void dispose() {
    _pendingToggle?.cancel();
    super.dispose();
  }

  bool _isDouble() {
    final now = DateTime.now();
    final last = _lastTap;
    final double = last != null && now.difference(last) < _doubleTap;
    _lastTap = double ? null : now;
    return double;
  }

  void _tap(TapUpDetails d, double width) {
    final a = widget.actions;
    final ui = a.ui;
    // A tap on the picture beside an open panel closes it, whatever the
    // pointer; on a phone the panel is a sheet that would otherwise stay.
    if (ui.panel != PlayerPanel.none) {
      ui.closePanel();
      return;
    }
    if (d.kind == PointerDeviceKind.touch) {
      final visible = ui.controlsVisible;
      final seeking =
          _lastSeek != null &&
          DateTime.now().difference(_lastSeek!) < _doubleTap;
      if (seeking || _isDouble()) {
        _pendingToggle?.cancel();
        _lastSeek = DateTime.now();
        final back = d.localPosition.dx < width / 2;
        a.seekBy(back ? -PlayerActions.seekStep : PlayerActions.seekStep);
      } else if (visible) {
        _pendingToggle = Timer(_doubleTap, a.togglePlay);
      }
      ui.wake();
      return;
    }
    if (_isDouble()) {
      a.togglePlay(acknowledge: false);
      a.toggleFullscreen();
    } else {
      a.togglePlay();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = PlayerUiScope.of(context);
    return LayoutBuilder(
      builder: (context, box) => MouseRegion(
        // The cursor leaves with the chrome so it does not sit on the picture.
        cursor: ui.controlsVisible
            ? MouseCursor.defer
            : SystemMouseCursors.none,
        onHover: (e) {
          if (e.kind == PointerDeviceKind.mouse) ui.wake();
        },
        // Around the taps rather than on them, so that between two fingers
        // tapping in quick succession a tap is still preferred.
        child: GestureDetector(
          supportedDevices: const {PointerDeviceKind.touch},
          onScaleStart: (_) => _pinched = false,
          onScaleUpdate: _pinch,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tap(d, box.maxWidth),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Docked playback can leave focus on the app's root scope. Listen outside
/// the focus tree so returning to the player also works in that state.
class MiniPlayerShortcut extends StatefulWidget {
  const MiniPlayerShortcut({
    super.key,
    required this.enabled,
    required this.onExpand,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onExpand;
  final Widget child;

  @override
  State<MiniPlayerShortcut> createState() => _MiniPlayerShortcutState();
}

class _MiniPlayerShortcutState extends State<MiniPlayerShortcut> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handle);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handle);
    super.dispose();
  }

  bool _handle(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (!widget.enabled ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyI ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    final context = FocusManager.instance.primaryFocus?.context;
    if (context != null &&
        (context.widget is EditableText ||
            context.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    widget.onExpand();
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
