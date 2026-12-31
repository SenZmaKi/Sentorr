import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../shared/theme/theme.dart';
import 'motion.dart';

/// Draws the central focus ring around [child] while [focused], and with a
/// TV remote lifts it slightly. Neither takes any room in the layout.
class FocusFrame extends StatelessWidget {
  const FocusFrame({
    super.key,
    required this.focused,
    required this.radius,
    this.color,
    required this.child,
  });

  final bool focused;
  final double radius;

  /// Overlay contexts supply their own focus role.
  final Color? color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = context.focusStyle;
    final framed = CustomPaint(
      foregroundPainter: _FocusRingPainter(
        visible: focused,
        color: color ?? context.colors.focus,
        radius: radius,
        style: style,
      ),
      child: child,
    );
    if (!style.lifts) return framed;
    return TweenAnimationBuilder(
      tween: Tween(end: focused && !reduceMotion(context) ? 1.0 : 0.0),
      duration: reduceMotion(context) ? Duration.zero : Motion.focus,
      curve: Motion.enter,
      child: framed,
      builder: (context, t, child) => _Lift(t: t, style: style, child: child),
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  _FocusRingPainter({
    required this.visible,
    required this.color,
    required this.radius,
    required this.style,
  });

  final bool visible;
  final Color color;
  final double radius;
  final SentorrFocusStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible) return;
    final out = style.gap + style.ring / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(out),
        Radius.circular(radius + out),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = style.ring
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_FocusRingPainter old) =>
      old.visible != visible ||
      old.color != color ||
      old.radius != radius ||
      old.style != style;
}

class _Lift extends SingleChildRenderObjectWidget {
  const _Lift({required this.t, required this.style, super.child});

  final double t;
  final SentorrFocusStyle style;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLift(t, style);

  @override
  void updateRenderObject(BuildContext context, _RenderLift renderObject) =>
      renderObject
        ..t = t
        ..style = style;
}

/// Scales what it paints about its centre, by an amount its size decides.
class _RenderLift extends RenderProxyBox {
  _RenderLift(this._t, this.style);

  SentorrFocusStyle style;
  double _t;
  set t(double value) {
    if (value == _t) return;
    _t = value;
    markNeedsPaint();
  }

  Matrix4 get _transform {
    final scale = style.scaleFor(size, _t);
    final center = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_t == 0) {
      layer = null;
      return super.paint(context, offset);
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_t > 0) transform.multiply(_transform);
  }
}
