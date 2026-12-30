import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../shared/theme/theme.dart';

/// Height of the dots' area, and of the years under it.
const plotHeight = 88.0;
const axisHeight = 20.0;

class CareerDot {
  const CareerDot(this.credit, this.center, this.radius, this.column);

  final ImdbFilmCredit credit;
  final Offset center;
  final double radius;

  /// Width of the year column the dot sits in.
  final double column;
}

/// Year columns across [width]; each year's credits stack up from the
/// axis, best rated lowest so a strong year reads solid at its base.
List<CareerDot> careerDots(
  List<ImdbFilmCredit> credits,
  int first,
  int last,
  double width,
) {
  final byYear = <int, List<ImdbFilmCredit>>{};
  for (final c in credits) {
    if (c.year case final y?) {
      byYear.putIfAbsent(y, () => []).add(c);
    }
  }
  final columns = last - first + 1;
  final column = width / columns;
  final tallest = byYear.values.fold(0, (m, l) => math.max(m, l.length));
  // Dots fill their column but never overflow the plot when stacked.
  final pitch = math.min(
    column.clamp(4.0, 14.0),
    (plotHeight - 4) / math.max(tallest, 1),
  );
  final radius = math.max(1.5, pitch / 2 - 1);
  return [
    for (final MapEntry(key: year, value: list) in byYear.entries)
      for (final (i, credit)
          in (list..sort(
                (a, b) => (b.title.rating ?? 0).compareTo(a.title.rating ?? 0),
              ))
              .indexed)
        CareerDot(
          credit,
          Offset(
            (year - first + 0.5) * column,
            plotHeight - pitch / 2 - i * pitch,
          ),
          radius,
          column,
        ),
  ];
}

class StripPainter extends CustomPainter {
  StripPainter({
    required this.dots,
    required this.first,
    required this.last,
    required this.hovered,
    required this.ink,
    required this.rule,
    required this.tick,
    required this.label,
  });

  final List<CareerDot> dots;
  final int first, last;
  final CareerDot? hovered;
  final Color ink, rule, tick;
  final TextStyle label;

  /// Rating 5 and below reads faint; 9 and above full strength.
  double _strength(double? rating) =>
      rating == null ? 0 : 0.2 + 0.8 * ((rating - 5) / 4).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    const plot = plotHeight;
    canvas.drawLine(
      const Offset(0, plot + 0.5),
      Offset(size.width, plot + 0.5),
      Paint()
        ..color = rule
        ..strokeWidth = 1,
    );
    _years(canvas, size);
    final fill = Paint();
    final hollow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = tick;
    for (final d in dots) {
      final rating = d.credit.title.rating;
      if (rating == null) {
        canvas.drawCircle(d.center, d.radius - 0.5, hollow);
      } else {
        fill.color = ink.withValues(alpha: _strength(rating));
        canvas.drawCircle(d.center, d.radius, fill);
      }
    }
    if (hovered case final h?) {
      // A guide down to the axis ties the dot to its year.
      canvas.drawLine(
        Offset(h.center.dx, h.center.dy + h.radius + 2),
        Offset(h.center.dx, plot),
        Paint()
          ..color = tick
          ..strokeWidth = 1,
      );
      canvas.drawCircle(h.center, h.radius, Paint()..color = ink);
      canvas.drawCircle(
        h.center,
        h.radius + 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = ink,
      );
    }
  }

  /// The first and last years at the ends, decades between where they
  /// do not crowd an end label.
  void _years(Canvas canvas, Size size) {
    const top = plotHeight + 6;
    final column = size.width / (last - first + 1);
    double x(int year) => (year - first + 0.5) * column;
    final drawn = <Rect>[];
    void put(int year, {required Alignment align}) {
      final text = TextPainter(
        text: TextSpan(text: '$year', style: label),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = switch (align) {
        Alignment.centerLeft => 0.0,
        Alignment.centerRight => size.width - text.width,
        _ => x(year) - text.width / 2,
      };
      final rect = Rect.fromLTWH(left, top, text.width, text.height);
      if (drawn.any((r) => r.inflate(Space.s8).overlaps(rect))) return;
      drawn.add(rect);
      canvas.drawLine(
        Offset(x(year), plotHeight),
        Offset(x(year), plotHeight + 3),
        Paint()
          ..color = tick
          ..strokeWidth = 1,
      );
      text.paint(canvas, rect.topLeft);
    }

    put(first, align: Alignment.centerLeft);
    if (last != first) put(last, align: Alignment.centerRight);
    for (var y = (first ~/ 10 + 1) * 10; y < last; y += 10) {
      put(y, align: Alignment.center);
    }
  }

  @override
  bool shouldRepaint(StripPainter old) =>
      old.dots != dots ||
      old.hovered != hovered ||
      old.ink != ink ||
      old.rule != rule ||
      old.label != label;
}
