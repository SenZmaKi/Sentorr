import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../imdb/models.dart';
import '../../components/buttons.dart';
import '../../components/interactive.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'career_painter.dart';
import 'person_format.dart';

/// A career at a glance: one column per year from the first credit to the
/// latest, one dot per credit stacked in its year. Brighter dots are rated
/// higher; hollow ones are unrated. A pointer names a dot below the axis by
/// resting on it and opens it with a click; a finger picks one by touch or
/// by sliding along, then opens it from below; a TV remote goes from dot to
/// dot with Left and Right. The list beneath is the accessible path to the
/// same credits.
class CareerStrip extends StatefulWidget {
  const CareerStrip({super.key, required this.credits, required this.onOpen});

  final List<ImdbFilmCredit> credits;
  final ValueChanged<ImdbTitle> onOpen;

  @override
  State<CareerStrip> createState() => _CareerStripState();
}

class _CareerStripState extends State<CareerStrip> {
  CareerDot? _hovered;

  @override
  void didUpdateWidget(CareerStrip old) {
    super.didUpdateWidget(old);
    // Another role's credits, or more of these: the dots have moved.
    if (widget.credits.length != old.credits.length) _hovered = null;
  }

  @override
  Widget build(BuildContext context) {
    final span = careerSpan(widget.credits);
    if (span == null) return const SizedBox.shrink();
    final (first, last) = span;
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final dots = careerDots(widget.credits, first, last, box.maxWidth);
        final years = last - first + 1;
        final peak = _peak(widget.credits);
        final undated = widget.credits.length - dots.length;
        final touch = context.input.isTouch;
        final remote = context.input == InputMode.remote;
        final label =
            '${dots.length} credits from $first to $last'
            '${peak == null ? '' : ', highest rated ${peak.title.title}'}';
        final how = remote
            ? 'Left and Right pick a credit, Select opens it.'
            : 'Each dot is a credit, in the year it began.';
        final strip = Column(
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
                  if (touch) {
                    setState(() => _hovered = hit);
                  } else if (hit != null) {
                    widget.onOpen(hit.credit.title);
                  }
                },
                onHorizontalDragUpdate: touch
                    ? (e) => _hover(dots, e.localPosition, nearest: true)
                    : null,
                child: CustomPaint(
                  size: Size(box.maxWidth, plotHeight + axisHeight),
                  painter: StripPainter(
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
              onOpen: touch ? widget.onOpen : null,
              summary: [
                '${dots.length} ${dots.length == 1 ? 'credit' : 'credits'}',
                years == 1 ? 'in $first' : 'across $years years',
                if (peak != null)
                  'highest rated ${peak.title.title} '
                      '(${peak.title.rating!.toStringAsFixed(1)}, of those '
                      'with 1,000 votes or more)',
                if (undated > 0) '$undated without a year not shown',
              ].join(' · '),
            ),
            const SizedBox(height: Space.s4),
            Text(
              '$how '
              'Brighter is rated higher; hollow is unrated.',
              style: context.type.caption.copyWith(color: c.foregroundMuted),
            ),
          ],
        );
        if (remote) {
          return _Scrubber(
            label: label,
            onStep: (by) => _step(dots, by),
            onLeave: () {
              if (mounted) setState(() => _hovered = null);
            },
            onOpen: () {
              if (_hovered case final dot?) widget.onOpen(dot.credit.title);
            },
            child: strip,
          );
        }
        return Semantics(label: label, excludeSemantics: true, child: strip);
      },
    );
  }

  /// Picks the dot [by] along from the picked one, starting at the latest.
  /// False past either end.
  bool _step(List<CareerDot> dots, int by) {
    if (dots.isEmpty) return false;
    final order = [...dots]
      ..sort((a, b) {
        final x = a.center.dx.compareTo(b.center.dx);
        return x != 0 ? x : b.center.dy.compareTo(a.center.dy);
      });
    final at = order.indexWhere((d) => d.credit == _hovered?.credit);
    final to = at < 0 ? order.length - 1 : at + by;
    if (to < 0 || to >= order.length) return false;
    setState(() => _hovered = order[to]);
    return true;
  }

  /// With [nearest], sliding between dots keeps the last one.
  void _hover(List<CareerDot> dots, Offset at, {bool nearest = false}) {
    final hit = _hit(dots, at);
    if (nearest && hit == null) return;
    if (hit != _hovered) setState(() => _hovered = hit);
  }

  /// The dot nearest the pointer within its column, so thin columns stay
  /// easy to aim at.
  CareerDot? _hit(List<CareerDot> dots, Offset at) {
    CareerDot? best;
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

/// The strip as one stop for a TV remote: Left and Right go along it until
/// its ends, and Select opens what is picked.
class _Scrubber extends StatelessWidget {
  const _Scrubber({
    required this.label,
    required this.onStep,
    required this.onLeave,
    required this.onOpen,
    required this.child,
  });

  final String label;

  /// Picks the credit so many along; false when there is none.
  final bool Function(int by) onStep;
  final VoidCallback onLeave;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    // The latest is picked on arrival, so what Select does is in view.
    onFocusChange: (focused) => focused ? onStep(0) : onLeave(),
    onKeyEvent: (_, e) {
      if (e is KeyUpEvent) return KeyEventResult.ignored;
      final by = switch (e.logicalKey) {
        LogicalKeyboardKey.arrowLeft => -1,
        LogicalKeyboardKey.arrowRight => 1,
        _ => 0,
      };
      return by != 0 && onStep(by)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    },
    child: Interactive(
      semanticLabel: label,
      onTap: onOpen,
      builder: (context, _) => child,
    ),
  );
}

ImdbFilmCredit? _peak(List<ImdbFilmCredit> credits) {
  ImdbFilmCredit? peak;
  for (final c in credits) {
    // A handful of votes is not a verdict.
    if (c.year == null ||
        c.title.rating == null ||
        (c.title.voteCount ?? 0) < 1000) {
      continue;
    }
    if (peak == null || c.title.rating! > peak.title.rating!) peak = c;
  }
  return peak;
}

/// One line under the strip: the hovered credit, or the career summary.
class _Readout extends StatelessWidget {
  const _Readout({required this.hovered, required this.summary, this.onOpen});

  final ImdbFilmCredit? hovered;
  final String summary;

  /// Set for touch, where picking a dot does not open it.
  final ValueChanged<ImdbTitle>? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = context.type.bodySmall;
    final h = hovered;
    final mono = context.type.technical.copyWith(color: c.foregroundMuted);
    final line = Text.rich(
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
      maxLines: h == null ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      strutStyle: StrutStyle.fromTextStyle(base, forceStrutHeight: true),
    );
    if (onOpen == null) return line;
    // The button's height is kept, so picking a dot shifts nothing.
    return SizedBox(
      height: context.density.iconButton,
      child: Row(
        children: [
          Expanded(child: line),
          if (h != null)
            SButton.ghost(label: 'Open', onPressed: () => onOpen!(h.title)),
        ],
      ),
    );
  }
}
