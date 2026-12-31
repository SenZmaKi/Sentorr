import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../settings/picture_settings.dart';
import 'player_actions.dart';
import 'player_ui.dart';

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
    widget.actions.local?.setPictureSize(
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
        // With no picture under the finger, a stray tap must not stop a film
        // in another room.
        if (a.local != null) _pendingToggle = Timer(_doubleTap, a.togglePlay);
      }
      ui.wake();
      return;
    }
    if (a.local == null) return;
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
