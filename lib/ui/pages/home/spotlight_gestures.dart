import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The spotlight's touch path for what a pointer gets from hover: a finger
/// resting on the hero pauses it ([onTouch]), and a horizontal swipe moves
/// to the next or previous title ([onSwipe] with +1 or -1). Mouse drags are
/// ignored so text selection and pointer gestures behave as before.
class SpotlightGestures extends StatefulWidget {
  const SpotlightGestures({
    super.key,
    required this.onTouch,
    required this.onSwipe,
    required this.child,
  });

  final VoidCallback onTouch;
  final ValueChanged<int> onSwipe;
  final Widget child;

  @override
  State<SpotlightGestures> createState() => _SpotlightGesturesState();
}

class _SpotlightGesturesState extends State<SpotlightGestures> {
  /// A fling this fast moves on whatever its length; a slower drag does once
  /// it covers [_minShare] of the hero.
  static const _minVelocity = 200.0, _minShare = .25;

  static const _fingers = {PointerDeviceKind.touch, PointerDeviceKind.stylus};

  double _dragged = 0;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      if (_fingers.contains(e.kind)) widget.onTouch();
    },
    child: GestureDetector(
      supportedDevices: _fingers,
      onHorizontalDragStart: (_) => _dragged = 0,
      onHorizontalDragUpdate: (d) => _dragged += d.primaryDelta ?? 0,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        final width = context.size?.width ?? double.infinity;
        final toward = v.abs() >= _minVelocity
            ? v
            : _dragged.abs() >= width * _minShare
            ? _dragged
            : 0;
        if (toward == 0) return;
        // Swiping left reveals the next title, as in a carousel.
        widget.onSwipe(toward < 0 ? 1 : -1);
      },
      child: widget.child,
    ),
  );
}
