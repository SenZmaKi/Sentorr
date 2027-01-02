import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../watching/history_log.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';

/// Height of the blocks' area, and of the dates under it.
const historyPlotHeight = 96.0;
const historyAxisHeight = 20.0;

/// Draws [columns] side by side, each movie and episode a block as tall as
/// how much of it was watched: solid when seen through, hollow when left
/// partway.
class HistoryStripPainter extends CustomPainter {
  HistoryStripPainter({
    required this.columns,
    required this.hovered,
    required this.picked,
    required this.grown,
    required this.ink,
    required this.rule,
    required this.tick,
    required this.band,
    required this.label,
  }) : super(repaint: grown);

  final List<HistoryColumn> columns;

  /// Places in [columns]; the others fade while one is [picked].
  final int? hovered, picked;

  /// Runs 0 to 1 as the blocks rise, the oldest first.
  final Animation<double> grown;
  final Color ink, rule, tick, band;
  final TextStyle label;

  static const _maxBlock = 24.0;

  /// Blocks shorter than this touch, or the gaps would be all there is.
  static const _gapFrom = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    const plot = historyPlotHeight;
    final column = size.width / columns.length;
    for (final at in {?picked, ?hovered}) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(at * column, 0, column, plot),
          const Radius.circular(Space.s4),
        ),
        Paint()..color = band,
      );
    }
    canvas.drawLine(
      const Offset(0, plot + 0.5),
      Offset(size.width, plot + 0.5),
      Paint()
        ..color = rule
        ..strokeWidth = 1,
    );
    final peak = columns.fold(1, (m, c) => math.max(m, c.watched.inSeconds));
    final width = math.min(_maxBlock, math.max(1.5, column * .76));
    for (final (i, c) in columns.indexed) {
      if (c.entries.isEmpty) continue;
      final faded = picked != null && i != picked && i != hovered;
      _stack(
        canvas,
        c,
        left: (i + .5) * column - width / 2,
        width: width,
        perSecond: (plot - Space.s4) / peak * _rise(i),
        strength: faded ? .3 : (i == hovered || i == picked ? 1 : .8),
      );
    }
    if (picked case final at?) {
      canvas.drawRect(
        Rect.fromLTWH(at * column, plot, column, 2),
        Paint()..color = ink,
      );
    }
    _dates(canvas, size, column);
  }

  double _rise(int i) {
    const spread = .6;
    final t = grown.value * (1 + spread) - spread * i / columns.length;
    return Curves.easeOutCubic.transform(t.clamp(0, 1));
  }

  void _stack(
    Canvas canvas,
    HistoryColumn c, {
    required double left,
    required double width,
    required double perSecond,
    required double strength,
  }) {
    final solid = Paint()..color = ink.withValues(alpha: strength);
    final faint = Paint()..color = ink.withValues(alpha: strength * .35);
    final hollow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = ink.withValues(alpha: strength * .7);
    var bottom = historyPlotHeight;
    for (final e in c.entries) {
      final height = e.watched.inSeconds * perSecond;
      final gap = height >= _gapFrom ? 1.0 : 0.0;
      final block = Rect.fromLTWH(left, bottom - height, width, height - gap);
      bottom -= height;
      if (block.height <= 0) continue;
      final radius = Radius.circular(math.min(2, block.height / 2));
      if (e.seen) {
        canvas.drawRRect(RRect.fromRectAndRadius(block, radius), solid);
      } else if (gap == 0 || width < _gapFrom) {
        // No room for an outline.
        canvas.drawRect(block, faint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(block.deflate(.5), radius),
          hollow,
        );
      }
    }
  }

  /// The ends first, then whichever months or years between do not crowd
  /// them.
  void _dates(Canvas canvas, Size size, double column) {
    final drawn = <Rect>[];
    void put(int at, String text, {double? align}) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: label),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (at + .5) * column;
      final left = align == null
          ? x - painter.width / 2
          : align * (size.width - painter.width);
      final rect = Rect.fromLTWH(
        left,
        historyPlotHeight + 7,
        painter.width,
        painter.height,
      );
      if (!drawn.any((r) => r.inflate(Space.s8).overlaps(rect))) {
        drawn.add(rect);
        canvas.drawLine(
          Offset(x, historyPlotHeight + 1),
          Offset(x, historyPlotHeight + 4),
          Paint()
            ..color = tick
            ..strokeWidth = 1,
        );
        painter.paint(canvas, rect.topLeft);
      }
      painter.dispose();
    }

    final months = columns.first.span.unit == HistoryUnit.month;
    String end(DateTime d) =>
        '${shortMonth(d.month)} ${months ? d.year : d.day}';
    put(columns.length - 1, end(columns.last.span.start), align: 1);
    put(0, end(columns.first.span.start), align: 0);
    for (var i = 1; i < columns.length - 1; i++) {
      final at = columns[i].span.start, before = columns[i - 1].span.start;
      if (at.year != before.year) {
        put(i, '${at.year}');
      } else if (!months && at.month != before.month) {
        put(i, shortMonth(at.month));
      }
    }
  }

  @override
  bool shouldRepaint(HistoryStripPainter old) =>
      old.columns != columns ||
      old.hovered != hovered ||
      old.picked != picked ||
      old.ink != ink ||
      old.band != band ||
      old.label != label;
}
