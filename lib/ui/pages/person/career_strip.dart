import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../shared/theme/theme.dart';
import 'person_format.dart';

/// A career at a glance: one column per year from the first credit to the
/// latest, one dot per credit stacked in its year. Brighter dots are rated
/// higher; hollow ones are unrated. Hovering names a dot below the axis
/// and tapping opens it. The list beneath is the accessible path to the
/// same credits, so the strip itself is a pointer convenience.
class CareerStrip extends StatefulWidget {
  const CareerStrip({super.key, required this.credits, required this.onOpen});

  final List<ImdbFilmCredit> credits;
  final ValueChanged<ImdbTitle> onOpen;

  static const double _plot = 88;
  static const double _axis = 20;

  @override
  State<CareerStrip> createState() => _CareerStripState();
}

class _CareerStripState extends State<CareerStrip> {
  _Dot? _hovered;

  @override
  Widget build(BuildContext context) {
    final span = careerSpan(widget.credits);
    if (span == null) return const SizedBox.shrink();
    final (first, last) = span;
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final dots = _layout(widget.credits, first, last, box.maxWidth);
        final years = last - first + 1;
        final peak = _peak(widget.credits);
        return Semantics(
          label:
              '${widget.credits.length} credits from $first to $last'
              '${peak == null ? '' : ', highest rated ${peak.title.title}'}',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MouseRegion(
                cursor: _hovered == null
                    ? MouseCursor.defer
                    : SystemMouseCursors.click,
                onHover: (e) => _hover(dots, e.localPosition),
                onExit: (_) => setState(() => _hovered = null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) {
                    final hit = _hit(dots, e.localPosition);
                    if (hit != null) widget.onOpen(hit.credit.title);
                  },
                  child: CustomPaint(
                    size: Size(
                      box.maxWidth,
                      CareerStrip._plot + CareerStrip._axis,
                    ),
                    painter: _StripPainter(
                      dots: dots,
                      first: first,
                      last: last,
                      hovered: _hovered,
                      ink: c.foreground,
                      rule: c.borderSubtle,
                      tick: c.borderStrong,
                      label: context.type.technical.copyWith(
                        color: c.foregroundMuted,
                        fontSize: 11,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.s8),
              _Readout(
                hovered: _hovered?.credit,
                summary: [
                  '${widget.credits.length} '
                      '${widget.credits.length == 1 ? 'credit' : 'credits'}',
                  years == 1 ? 'in $first' : 'across $years years',
                  if (peak != null)
                    'highest rated ${peak.title.title} '
                        '(${peak.title.rating!.toStringAsFixed(1)})',
                ].join(' · '),
              ),
            ],
          ),
        );
      },
    );
  }

  void _hover(List<_Dot> dots, Offset at) {
    final hit = _hit(dots, at);
    if (hit != _hovered) setState(() => _hovered = hit);
  }

  /// The dot nearest the pointer within its column, so thin columns stay
  /// easy to aim at.
  _Dot? _hit(List<_Dot> dots, Offset at) {
    _Dot? best;
    var distance = double.infinity;
    for (final d in dots) {
      if ((d.center.dx - at.dx).abs() > d.column / 2 + 2) continue;
      final gap = (d.center - at).distance;
      if (gap < distance && gap < d.radius + 12) {
        best = d;
        distance = gap;
      }
    }
    return best;
  }
}

ImdbFilmCredit? _peak(List<ImdbFilmCredit> credits) {
  ImdbFilmCredit? peak;
  for (final c in credits) {
    // A handful of votes is not a verdict.
    if (c.title.rating == null || (c.title.voteCount ?? 0) < 1000) continue;
    if (peak == null || c.title.rating! > peak.title.rating!) peak = c;
  }
  return peak;
}

class _Dot {
  const _Dot(this.credit, this.center, this.radius, this.column);

  final ImdbFilmCredit credit;
  final Offset center;
  final double radius;

  /// Width of the year column the dot sits in.
  final double column;
}

/// Year columns across [width]; each year's credits stack up from the
/// axis, best rated lowest so a strong year reads solid at its base.
List<_Dot> _layout(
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
    (CareerStrip._plot - 4) / math.max(tallest, 1),
  );
  final radius = math.max(1.5, pitch / 2 - 1);
  return [
    for (final MapEntry(key: year, value: list) in byYear.entries)
      for (final (i, credit)
          in (list..sort(
                (a, b) => (b.title.rating ?? 0).compareTo(a.title.rating ?? 0),
              ))
              .indexed)
        _Dot(
          credit,
          Offset(
            (year - first + 0.5) * column,
            CareerStrip._plot - pitch / 2 - i * pitch,
          ),
          radius,
          column,
        ),
  ];
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.dots,
    required this.first,
    required this.last,
    required this.hovered,
    required this.ink,
    required this.rule,
    required this.tick,
    required this.label,
  });

  final List<_Dot> dots;
  final int first, last;
  final _Dot? hovered;
  final Color ink, rule, tick;
  final TextStyle label;

  /// Rating 5 and below reads faint; 9 and above full strength.
  double _strength(double? rating) =>
      rating == null ? 0 : 0.2 + 0.8 * ((rating - 5) / 4).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    const plot = CareerStrip._plot;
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
    const top = CareerStrip._plot + 6;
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
        Offset(x(year), CareerStrip._plot),
        Offset(x(year), CareerStrip._plot + 3),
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
  bool shouldRepaint(_StripPainter old) =>
      old.dots != dots ||
      old.hovered != hovered ||
      old.ink != ink ||
      old.rule != rule ||
      old.label != label;
}

/// One line under the strip: the hovered credit, or the career summary.
class _Readout extends StatelessWidget {
  const _Readout({required this.hovered, required this.summary});

  final ImdbFilmCredit? hovered;
  final String summary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = context.type.bodySmall;
    final h = hovered;
    final mono = context.type.technical.copyWith(color: c.foregroundMuted);
    return Text.rich(
      h == null
          ? TextSpan(
              text: summary,
              style: base.copyWith(color: c.foregroundMuted),
            )
          : TextSpan(
              children: [
                TextSpan(text: '${h.year ?? ''}  ', style: mono),
                TextSpan(
                  text: h.title.title,
                  style: base.copyWith(
                    color: c.foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (roleLabel(h) case final role?)
                  TextSpan(
                    text: '  $role',
                    style: base.copyWith(color: c.foregroundSecondary),
                  ),
                if (h.title.rating case final r?) ...[
                  const TextSpan(text: '  '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(
                      Icons.star_rounded,
                      size: IconSizes.metadata,
                      color: c.foregroundMuted,
                    ),
                  ),
                  TextSpan(text: ' ${r.toStringAsFixed(1)}', style: mono),
                ],
              ],
            ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      strutStyle: StrutStyle.fromTextStyle(base, forceStrutHeight: true),
    );
  }
}
