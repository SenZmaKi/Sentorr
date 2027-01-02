import 'package:flutter/material.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../components/motion.dart';
import '../../../components/strip_scrubber.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import 'history_format.dart';
import 'history_strip_painter.dart';

/// The whole history at a glance, and the way to any part of it: a column
/// per day, or per week or month once there are too many, holding a block
/// for each movie and episode. A pointer names a column by resting on it; a
/// finger by sliding along; a TV remote goes along with Left and Right.
/// Picking one shows only that time in the list beneath, and picking it again
/// shows everything.
class HistoryStrip extends StatefulWidget {
  const HistoryStrip({
    super.key,
    required this.entries,
    required this.span,
    required this.onPick,
  });

  final List<WatchEntry> entries;

  /// The time now shown; null for all of it.
  final HistorySpan? span;
  final ValueChanged<HistorySpan?> onPick;

  @override
  State<HistoryStrip> createState() => _HistoryStripState();
}

class _HistoryStripState extends State<HistoryStrip>
    with SingleTickerProviderStateMixin {
  /// Narrower columns are hard to aim at.
  static const _minColumn = 10.0;

  late final _grown = AnimationController(
    vsync: this,
    duration: Motion.spotlightFade,
  );
  DateTime? _hovered;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_grown.isAnimating || _grown.isCompleted) return;
    reduceMotion(context) ? _grown.value = 1 : _grown.forward();
  }

  @override
  void dispose() {
    _grown.dispose();
    super.dispose();
  }

  void _hover(DateTime? start) {
    if (mounted && start != _hovered) setState(() => _hovered = start);
  }

  void _pick(HistoryColumn? column) => widget.onPick(
    column == null || column.span == widget.span ? null : column.span,
  );

  /// The column with something in it at [x], or the [nearest] to it.
  static HistoryColumn? _at(
    List<HistoryColumn> columns,
    double x,
    double width, {
    bool nearest = false,
  }) {
    final at = (x / width * columns.length).floor().clamp(
      0,
      columns.length - 1,
    );
    for (var off = 0; off < (nearest ? columns.length : 1); off++) {
      for (final i in {at - off, at + off}) {
        if (i >= 0 && i < columns.length && columns[i].entries.isNotEmpty) {
          return columns[i];
        }
      }
    }
    return null;
  }

  /// Goes to the filled column [by] along, starting at the one picked or the
  /// latest. False past either end.
  bool _step(List<HistoryColumn> columns, int? picked, int by) {
    final filled = [
      for (final c in columns)
        if (c.entries.isNotEmpty) c.span.start,
    ];
    if (filled.isEmpty) return false;
    final at = filled.indexOf(_hovered ?? DateTime(0));
    final start = picked == null
        ? -1
        : filled.indexOf(columns[picked].span.start);
    final to = at >= 0 ? at + by : (start < 0 ? filled.length - 1 : start);
    if (to < 0 || to >= filled.length) return false;
    _hover(filled[to]);
    return true;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = historyColumns(
        widget.entries,
        most: (box.maxWidth / _minColumn).floor().clamp(1, 120),
        now: DateTime.now(),
      );
      if (columns.isEmpty) return const SizedBox.shrink();
      final c = context.colors;
      final unit = columns.first.span.unit;
      int? placeOf(DateTime? start) {
        if (start == null) return null;
        final i = columns.indexWhere((c) => c.span.start == start);
        return i < 0 ? null : i;
      }

      final hovered = placeOf(_hovered);
      // Picked at another width, it may have been a day of this week.
      final picked = switch (widget.span) {
        final span? => placeOf(unit.startOf(span.start)),
        null => null,
      };
      final touch = context.input.isTouch;
      final remote = context.input == InputMode.remote;
      final summary = _summary(columns, unit);
      final shown = hovered ?? picked;
      final strip = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: hovered == null
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            onHover: (e) => _hover(
              _at(columns, e.localPosition.dx, box.maxWidth)?.span.start,
            ),
            onExit: (_) => _hover(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (e) => _pick(
                _at(columns, e.localPosition.dx, box.maxWidth, nearest: touch),
              ),
              onHorizontalDragUpdate: touch
                  ? (e) => _hover(
                      _at(
                        columns,
                        e.localPosition.dx,
                        box.maxWidth,
                        nearest: true,
                      )?.span.start,
                    )
                  : null,
              onHorizontalDragEnd: touch
                  ? (_) {
                      final at = placeOf(_hovered);
                      _hover(null);
                      if (at != null) widget.onPick(columns[at].span);
                    }
                  : null,
              onHorizontalDragCancel: touch ? () => _hover(null) : null,
              child: CustomPaint(
                size: Size(box.maxWidth, historyPlotHeight + historyAxisHeight),
                painter: HistoryStripPainter(
                  columns: columns,
                  hovered: hovered,
                  picked: picked,
                  grown: _grown,
                  ink: c.foreground,
                  rule: c.borderSubtle,
                  tick: c.borderStrong,
                  band: c.stateHover,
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
            column: shown == null ? null : columns[shown],
            summary: summary,
          ),
          const SizedBox(height: Space.s4),
          Text(
            'Each block is a movie or episode, on the ${unit.name} you last '
            'watched it. Hollow was left partway. '
            '${remote ? 'Left and Right go along, Select shows' : 'Pick'} '
            '${remote ? 'only that ${unit.name}' : 'a ${unit.name} to see only that'}.',
            style: context.type.caption.copyWith(color: c.foregroundMuted),
          ),
        ],
      );
      if (!remote) {
        // The list beneath is the accessible path to the same entries.
        return Semantics(label: summary, excludeSemantics: true, child: strip);
      }
      return StripScrubber(
        label: 'Viewing by ${unit.name}, $summary',
        onStep: (by) => _step(columns, picked, by),
        onLeave: () => _hover(null),
        onOpen: () {
          if (placeOf(_hovered) case final at?) _pick(columns[at]);
        },
        child: strip,
      );
    },
  );

  String _summary(List<HistoryColumn> columns, HistoryUnit unit) {
    final most = columns.reduce((a, b) => b.watched > a.watched ? b : a);
    final filled = columns.where((c) => c.entries.isNotEmpty).length;
    return [
      '${stampLabel(watchedIn(widget.entries))} watched',
      tallyLabel(widget.entries),
      if (filled > 1)
        'most in one ${unit.name}: ${stampLabel(most.watched)}, '
            '${spanLabel(most.span)}',
    ].join(' · ');
  }
}

/// One line under the strip: the column pointed at or picked, or the whole.
class _Readout extends StatelessWidget {
  const _Readout({required this.column, required this.summary});

  final HistoryColumn? column;
  final String summary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = context.type.bodySmall;
    final mono = context.type.technical.copyWith(color: c.foregroundMuted);
    final quiet = base.copyWith(color: c.foregroundSecondary);
    final shown = column;
    // Two lines are kept, so pointing at a column shifts nothing.
    return Stack(
      children: [
        ExcludeSemantics(
          child: Visibility.maintain(
            visible: false,
            child: Text(summary, style: base, maxLines: 2),
          ),
        ),
        Text.rich(
          shown == null
              ? TextSpan(
                  text: summary,
                  style: base.copyWith(color: c.foregroundMuted),
                )
              : TextSpan(
                  children: [
                    TextSpan(
                      text: spanLabel(shown.span),
                      style: base.copyWith(
                        color: c.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(
                      text: '  ${stampLabel(shown.watched)}',
                      style: mono,
                    ),
                    TextSpan(
                      text: shown.entries.isEmpty
                          ? '  Nothing watched'
                          : '  ${namesLabel(shown.entries.reversed)}',
                      style: quiet,
                    ),
                  ],
                ),
          maxLines: shown == null ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          strutStyle: StrutStyle.fromTextStyle(base, forceStrutHeight: true),
        ),
      ],
    );
  }
}
