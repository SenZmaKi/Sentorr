import 'package:flutter/widgets.dart';

import 'launch_intro_painter.dart';

/// The light theme's: the play shape flashes as an instant camera, and the
/// picture slides out on a photo, blank until it develops.
class CameraIntroPainter extends LaunchIntroPainter {
  CameraIntroPainter({
    required super.art,
    required super.opening,
    required super.showing,
    required super.into,
    required super.picture,
  });

  static const _card = Color(0xFFFFFFFF);
  static const _undeveloped = Color(0xFF3A3D40);
  static const _fresh = Color(0xFFFFF3DF);

  /// From the middle of the play shape to the top of the picture, clear of
  /// the mark.
  static const _below = 87.5;

  static Paint _shadow(double opacity, double blur) => Paint()
    ..color = Color.fromRGBO(0, 0, 0, opacity)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

  @override
  Offset rest(Size size) => Offset(0, _below + size.height / 2);

  @override
  void paintScene(
    Canvas canvas,
    Rect frame, {
    required double ms,
    required double move,
    required void Function(VoidCallback draw) press,
  }) {
    final out = LaunchIntroPainter.span(ms, 170, 620, Curves.easeOutCubic);
    if (out > 0) _photo(canvas, frame, out, move);
    press(() {
      paintMark(canvas);
      final flash =
          LaunchIntroPainter.span(ms, 110, 150) *
          (1 - LaunchIntroPainter.span(ms, 170, 420));
      if (flash == 0) return;
      canvas.drawPath(
        play,
        Paint()
          ..color = _card.withValues(alpha: flash)
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 14),
      );
    });
  }

  void _photo(Canvas canvas, Rect rest, double out, double move) {
    final frame = rest.translate(0, (middle.dy - rest.center.dy) * (1 - out));
    final card = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        frame.left - 5,
        frame.top - 5,
        frame.right + 5,
        frame.bottom + 14,
      ),
      const Radius.circular(2.5),
    );
    // Out of a slot along the mark's lower ribbon; a wide photo would show
    // either side of the rest.
    canvas
      ..save()
      ..clipPath(
        Path()..addPolygon([
          middle + const Offset(-400, 80),
          middle + const Offset(400, 8),
          middle + const Offset(400, 600),
          middle + const Offset(-400, 600),
        ], true),
      )
      ..drawRRect(card.shift(const Offset(0, 4)), _shadow(0.28 * out, 7))
      ..drawRRect(card, Paint()..color = _card)
      ..drawRect(frame, Paint()..color = _undeveloped);
    if (showing.value > 0) {
      paintPicture(
        canvas,
        frame,
        opacity: Curves.easeInOutSine.transform(showing.value),
        focus: LaunchIntroPainter.span(move, 0.25, 0.95),
        wash: _fresh.withValues(
          alpha: 0.45 * (1 - LaunchIntroPainter.span(move, 0.1, 0.9)),
        ),
      );
    }
    canvas.restore();
  }
}
