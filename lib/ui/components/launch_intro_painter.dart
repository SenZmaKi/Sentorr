import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'launch_intro.dart';
import 'launch_intro_art.dart';

/// Draws [LaunchIntro]: the mark is pressed, a small picture of the app comes
/// out of it, and the view goes into the picture. How it comes out is the
/// theme's own.
abstract class LaunchIntroPainter extends CustomPainter {
  LaunchIntroPainter({
    required this.art,
    required this.opening,
    required this.showing,
    required this.into,
    required this.picture,
  }) : super(repaint: Listenable.merge([opening, showing, into, picture]));

  final LaunchIntroArt art;
  final Animation<double> opening, showing, into;
  final ValueListenable<LaunchIntroPicture?> picture;

  static const _icon = LaunchIntroArt.icon;

  /// The middle of the play shape. This and the shape are in the icon
  /// artwork's pixels.
  static const _center = Offset(503.7, 502.6);

  /// The play shape: its edges run on to these corners, rounded off.
  static const _corners = [
    Offset(430.6, 378.7),
    Offset(654.9, 502.6),
    Offset(430.6, 627.0),
  ];
  static const _rounding = 22.3;

  /// The most room the picture takes before the view goes into it.
  static const _pictureBox = Size(100, 117);

  /// How much of [into] is the move; the rest fades to the app itself.
  static const _moving = 0.85;

  /// Pressed, springing back past rest, then settling. In milliseconds.
  static final _press = TweenSequence<double>([
    _part(1, 0.91, 140, Curves.easeOutCubic),
    _part(0.91, 1.04, 180, Curves.easeInOutSine),
    _part(1.04, 1, 380, Curves.easeInOutSine),
    TweenSequenceItem(tween: ConstantTween(1), weight: 50),
  ]);

  static TweenSequenceItem<double> _part(
    double from,
    double to,
    double weight,
    Curve curve,
  ) => TweenSequenceItem(
    tween: Tween(begin: from, end: to).chain(CurveTween(curve: curve)),
    weight: weight,
  );

  /// In the launch icon's space, as is everything drawn with the mark.
  late final middle = art.place(_center);
  late final corners = _corners.map(art.place).toList();
  late final play = _rounded();

  Path _rounded() {
    final rounding = _rounding * art.scale;
    final path = Path();
    for (var i = 0; i < corners.length; i++) {
      final at = corners[i];
      final before = corners[(i + corners.length - 1) % corners.length];
      final after = corners[(i + 1) % corners.length];
      final from = at + (before - at) / (before - at).distance * rounding;
      final to = at + (after - at) / (after - at).distance * rounding;
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
    }
    return path..close();
  }

  static double span(
    double t,
    double from,
    double to, [
    Curve curve = Curves.easeInOutSine,
  ]) => curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  /// Where a picture of [size] comes to rest, from the middle of the play
  /// shape.
  Offset rest(Size size);

  /// The mark, and the picture at [frame]. [press] draws what is pressed with
  /// it; [ms] is how far into [opening] it is, and [move] how far into the
  /// picture.
  void paintScene(
    Canvas canvas,
    Rect frame, {
    required double ms,
    required double move,
    required void Function(VoidCallback draw) press,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final all = Offset.zero & size;
    final move = (into.value / _moving).clamp(0.0, 1.0);
    if (move == 1) {
      final fade = 1 - span(into.value, _moving, 1);
      paintPicture(canvas, all, opacity: fade, focus: 1);
      return;
    }

    final origin = all.center - const Offset(_icon, _icon) / 2;
    final fitted = applyBoxFit(BoxFit.contain, size, _pictureBox).destination;
    final frame = Rect.fromCenter(
      center: middle + rest(fitted),
      width: fitted.width,
      height: fitted.height,
    );
    // Growing about this point alone, the picture comes to fill the view.
    final full = size.width / frame.width;
    final about = (all.center - (origin + frame.center) * full) / (1 - full);
    final zoom = pow(full, Curves.easeInOutCubic.transform(move)).toDouble();

    canvas
      ..save()
      ..clipRect(all)
      ..drawRect(all, Paint()..color = art.background)
      ..translate(about.dx, about.dy)
      ..scale(zoom)
      ..translate(origin.dx - about.dx, origin.dy - about.dy);
    paintScene(
      canvas,
      frame,
      ms: opening.value * LaunchIntro.opening.inMilliseconds,
      move: move,
      press: (draw) {
        canvas
          ..save()
          ..translate(middle.dx, middle.dy)
          ..scale(_press.evaluate(opening))
          ..translate(-middle.dx, -middle.dy);
        draw();
        canvas.restore();
      },
    );
    canvas.restore();
  }

  void paintMark(Canvas canvas, {double dim = 0}) => canvas.drawImageRect(
    art.mark,
    Offset.zero & Size(art.mark.width.toDouble(), art.mark.height.toDouble()),
    const Rect.fromLTWH(0, 0, _icon, _icon),
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.mode(
        art.background.withValues(alpha: dim),
        BlendMode.srcATop,
      ),
  );

  /// The app's picture: [focus] sharpens it, and [wash] lies over it.
  void paintPicture(
    Canvas canvas,
    Rect frame, {
    required double opacity,
    required double focus,
    Color? wash,
  }) {
    void draw(ui.Image image, double opacity) => canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      frame,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
    void fill(Color color) => canvas.drawRect(
      frame,
      Paint()..color = color.withValues(alpha: color.a * opacity),
    );
    final shown = picture.value;
    if (shown == null) return fill(art.background);
    if (focus < 1) draw(shown.soft, opacity);
    if (focus > 0) draw(shown.sharp, opacity * focus);
    if (wash != null && wash.a > 0) fill(wash);
  }

  @override
  bool shouldRepaint(LaunchIntroPainter old) => old.art != art;
}
