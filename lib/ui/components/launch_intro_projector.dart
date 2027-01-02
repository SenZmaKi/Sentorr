import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'launch_intro_painter.dart';

/// The dark theme's: the play shape lights up as a projector's lamp, and its
/// beam throws the picture.
class ProjectorIntroPainter extends LaunchIntroPainter {
  ProjectorIntroPainter({
    required super.art,
    required super.opening,
    required super.showing,
    required super.into,
    required super.picture,
  });

  static const _lamp = Color(0xFFFFF4DC);
  static const _beam = Color(0xFFFFF0D2);
  static const _glow = Color(0xFFFFECC8);

  @override
  Offset rest(Size size) => const Offset(122, 0);

  @override
  void paintScene(
    Canvas canvas,
    Rect frame, {
    required double ms,
    required double move,
    required void Function(VoidCallback draw) press,
  }) {
    press(() => _projector(canvas, ms));
    if (showing.value == 0) return;
    canvas.clipRRect(
      RRect.fromRectAndRadius(frame, Radius.circular(4 * (1 - move))),
    );
    paintPicture(
      canvas,
      frame,
      opacity: Curves.easeInOutSine.transform(showing.value),
      focus: LaunchIntroPainter.span(move, 0.25, 0.95),
      wash: _lamp.withValues(
        alpha: 0.5 * (1 - LaunchIntroPainter.span(move, 0.1, 0.9)),
      ),
    );
  }

  void _projector(Canvas canvas, double ms) {
    final lamp = LaunchIntroPainter.span(ms, 140, 520);
    final reach = LaunchIntroPainter.span(ms, 140, 600, Curves.easeOutCubic);
    paintMark(canvas, dim: 0.5 * lamp);
    if (lamp == 0) return;

    final top = corners.first + const Offset(3, 6);
    final bottom = corners.last + const Offset(3, -6);
    final far = middle.dx + 260 * reach;
    canvas
      ..drawPath(
        Path()
          ..moveTo(top.dx, top.dy)
          ..lineTo(far, top.dy + (middle.dy - 170 - top.dy) * reach)
          ..lineTo(far, bottom.dy + (middle.dy + 170 - bottom.dy) * reach)
          ..lineTo(bottom.dx, bottom.dy)
          ..close(),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.linear(
            middle,
            middle + Offset(max(1, 230 * reach), 0),
            [_beam.withValues(alpha: 0.6 * lamp), _beam.withValues(alpha: 0)],
          ),
      )
      ..drawCircle(
        middle,
        110,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(middle, 110, [
            _glow.withValues(alpha: 0.5 * lamp),
            _glow.withValues(alpha: 0),
          ]),
      )
      ..drawPath(play, Paint()..color = _lamp.withValues(alpha: lamp));
  }
}
