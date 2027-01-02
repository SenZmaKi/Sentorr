import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../settings/picture_settings.dart';
import 'player_actions.dart';
import 'player_ui.dart';

/// Pointer input on the picture itself. Mouse: click plays or pauses at
/// once, and a double click also toggles full screen (undoing the first
/// click's toggle, as YouTube does).
///
/// Touch: a tap shows hidden controls, and with them up plays or pauses once no
/// second tap follows; a double tap on either half seeks 10 s that way, and taps
/// that keep coming seek on. Holding plays at twice the speed until let go. Pulling up
/// opens the episodes, and down docks the player. Pinching out fills the
/// screen with the picture, and in fits it again.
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

  /// How far a finger goes before a pull up or down counts.
  static const _pull = 64.0;

  /// This gesture has been answered; each is once.
  bool _answered = false;
  Offset _pulled = Offset.zero;

  void _scale(ScaleUpdateDetails d) {
    if (_answered) return;
    if (d.pointerCount < 2) {
      _pulled += d.focalPointDelta;
      if (_pulled.dy.abs() < _pull || _pulled.dy.abs() < _pulled.dx.abs() * 2) {
        return;
      }
      _answered = true;
      return _pulled.dy < 0 ? _pullUp() : _pullDown();
    }
    if (d.scale > _pinchIn && d.scale < _pinchOut) return;
    _answered = true;
    widget.actions.local?.setPictureSize(
      d.scale > 1 ? PictureSize.fill : PictureSize.fit,
    );
  }

  void _pullUp() {
    final a = widget.actions, queue = a.controls.session.value?.queue;
    if (a.ui.panel != PlayerPanel.none || queue == null) return;
    a.ui.toggle(PlayerPanel.queue);
  }

  void _pullDown() {
    final a = widget.actions;
    if (a.ui.panel != PlayerPanel.none) return a.ui.closePanel();
    unawaited(a.minimize());
  }

  static const _held = 2.0;

  /// The speed to go back to once let go.
  double? _before;

  void _hurry() {
    final engine = widget.actions.local?.engine;
    if (engine == null || !engine.state.playing) return;
    if (widget.actions.ui.panel != PlayerPanel.none) return;
    _before = engine.state.rate;
    // Past the viewer's own speed, which this must not be remembered as.
    unawaited(engine.player.setRate(_held));
    widget.actions.ui.flash(
      PlayerFeedback(Icons.fast_forward_rounded, label: rateLabel(_held)),
    );
  }

  void _relax() {
    final before = _before;
    if (before == null) return;
    _before = null;
    unawaited(widget.actions.local?.engine.player.setRate(before));
  }

  @override
  void dispose() {
    _relax();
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
    // With a panel open, a tap on the picture is only the way back to it.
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
      } else if (visible && a.local != null) {
        // With no picture under the finger, a stray tap must not stop a film
        // in another room.
        _pendingToggle = Timer(_doubleTap, a.togglePlay);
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
          onScaleStart: (_) {
            _answered = false;
            _pulled = Offset.zero;
          },
          onScaleUpdate: _scale,
          onLongPressStart: (_) => _hurry(),
          onLongPressEnd: (_) => _relax(),
          onLongPressCancel: _relax,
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
