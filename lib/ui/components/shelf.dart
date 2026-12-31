import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'motion.dart';
import 'remote/remote.dart';
import 'section_header.dart';
import 'shelf_arrow.dart';
import 'shelf_end.dart';

/// A titled, horizontally scrolling row of tiles. Tiles share one width so
/// the row height can be derived from the tile's aspect ratio and text.
/// Paging arrows float over the row's edges while it is hovered. With a TV
/// remote it is a [FocusGroup.row], and what its header offers follows the
/// last tile, so going up and down the page takes one press a row.
class Shelf extends StatefulWidget {
  const Shelf({
    super.key,
    required this.icon,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    this.itemId,
    required this.tileWidth,
    required this.tileHeight,
    required this.artworkHeight,
    required this.gutter,
    this.subtitle,
    this.subtitleLink,
    this.count,
    this.message,
    this.reveal = false,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Replaces [subtitle] when it names a title to open.
  final Widget? subtitleLink;
  final String? count;

  /// Replaces the tiles (e.g. an error) while keeping the row's height.
  final Widget? message;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// What tells an item apart, unique in the row, or null for a tile that
  /// is not one. Tiles then keep their state and focus as others come, go
  /// and change places.
  final Object? Function(int index)? itemId;
  final double tileWidth;

  /// Full tile height including text; text scaling is the caller's to apply.
  final double tileHeight;

  /// Arrows centre on the artwork rather than the whole tile.
  final double artworkHeight;

  /// Horizontal page gutter; tiles scroll under it to the window edge.
  final double gutter;

  /// Stagger the first screenful of tiles in as content arrives.
  final bool reveal;

  /// Trailing control in the row's header; with a TV remote, after the last
  /// tile, unless there are none.
  final Widget? action;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  // Room around tiles for raised shadows and what focus draws outside them.
  double get _bleed => math.max(
    Space.s8,
    (context.focusStyle.reach / Space.s4).ceil() * Space.s4,
  );
  final _scroll = ScrollController();
  bool _hovered = false;
  bool _canBack = false;
  bool _canForward = false;

  // Each tile's stair, kept so rebuilds leave its wrapper (and state) alone
  // and scrolling back does not replay the entrance.
  final _steps = <int, int>{};
  // Shared with the page when it keeps a [RevealMemory], so a row rebuilt
  // after scrolling the page away and back stays settled.
  late final Set<Object> _played = RevealMemory.maybeOf(context) ?? {};
  // Tiles entering in the current frame; each climbs one step above the last.
  int _stairs = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateEdges);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _updateEdges() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final back = p.pixels > p.minScrollExtent + 1;
    final forward = p.pixels < p.maxScrollExtent - 1;
    if (back != _canBack || forward != _canForward) {
      setState(() {
        _canBack = back;
        _canForward = forward;
      });
    }
  }

  void _page(int direction) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final step = p.viewportDimension - widget.gutter * 2;
    final target = (p.pixels + direction * step).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork * 1.5,
      curve: Motion.change,
    );
  }

  /// The header's controls stand at the end of the row instead.
  bool get _ends =>
      context.input == InputMode.remote &&
      widget.message == null &&
      widget.itemCount > 0 &&
      (widget.action != null || widget.subtitleLink != null);

  static const _endKey = ValueKey('Shelf end');

  Widget _item(BuildContext context, int i) {
    if (i == widget.itemCount) {
      return FocusItem(
        key: _endKey,
        index: i,
        id: _endKey,
        child: ShelfEnd(
          height: widget.artworkHeight,
          maxWidth: widget.tileWidth,
          link: widget.subtitleLink,
          action: widget.action,
        ),
      );
    }
    final id = widget.itemId?.call(i);
    return FocusItem(
      key: id == null ? null : ValueKey(id),
      index: i,
      id: id,
      child: _tile(context, i),
    );
  }

  int? _indexOf(Key key) {
    if (key == _endKey) return _ends ? widget.itemCount : null;
    final id = widget.itemId;
    if (id == null || key is! ValueKey) return null;
    for (var i = 0; i < widget.itemCount; i++) {
      if (id(i) == key.value) return i;
    }
    return null;
  }

  Widget _tile(BuildContext context, int i) {
    final tile = SizedBox(
      width: widget.tileWidth,
      child: widget.itemBuilder(context, i),
    );
    if (!widget.reveal) return tile;
    // Tiles are built only as they near the viewport, so a tile new to the
    // row steps up into place, one stair after the one before it.
    final step = _steps.putIfAbsent(i, () {
      if (_stairs == 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _stairs = 0);
      }
      return _stairs++;
    });
    return Reveal(
      delay: Duration(milliseconds: 80 * step),
      offset: Space.s24 + Space.s8 * step.clamp(0, 4),
      shift: Space.s32,
      duration: Motion.reveal * 1.8,
      animate: !_played.contains((widget.title, i)),
      onDone: () => _played.add((widget.title, i)),
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ends = _ends;
    final count = widget.itemCount + (ends ? 1 : 0);
    final link = widget.subtitleLink;
    final arrowTop =
        _bleed + widget.artworkHeight / 2 - ControlHeights.touch / 2;
    final row = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.gutter),
          child: SectionHeader(
            icon: widget.icon,
            title: widget.title,
            subtitle: widget.subtitle,
            subtitleLink: ends && link != null
                ? ExcludeFocus(child: link)
                : link,
            count: widget.count,
            action: ends ? null : widget.action,
          ),
        ),
        SizedBox(height: Space.s16 - _bleed),
        SizedBox(
          height: widget.tileHeight + _bleed * 2,
          child: widget.message != null
              ? Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.gutter),
                  child: widget.message,
                )
              : MouseRegion(
                  onEnter: (_) {
                    _updateEdges();
                    setState(() => _hovered = true);
                  },
                  onExit: (_) => setState(() => _hovered = false),
                  child: Stack(
                    children: [
                      NotificationListener<ScrollMetricsNotification>(
                        // Tiles arriving under a still pointer too.
                        onNotification: (_) {
                          _updateEdges();
                          return false;
                        },
                        child: ListView.separated(
                          controller: _scroll,
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.gutter,
                            vertical: _bleed,
                          ),
                          // Build tiles as they enter so their entrance is
                          // seen; a remote needs the next one to go to.
                          scrollCacheExtent: ScrollCacheExtent.pixels(
                            context.input == InputMode.remote
                                ? widget.tileWidth + Space.s16
                                : 0,
                          ),
                          itemCount: count,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: Space.s16),
                          findItemIndexCallback: _indexOf,
                          itemBuilder: _item,
                        ),
                      ),
                      Positioned(
                        left: Space.s8,
                        top: arrowTop,
                        child: ShelfArrow(
                          visible: _hovered && _canBack,
                          icon: Icons.chevron_left_rounded,
                          label: 'Scroll ${widget.title} back',
                          onTap: () => _page(-1),
                        ),
                      ),
                      Positioned(
                        right: Space.s8,
                        top: arrowTop,
                        child: ShelfArrow(
                          visible: _hovered && _canForward,
                          icon: Icons.chevron_right_rounded,
                          label: 'Scroll ${widget.title} forward',
                          onTap: () => _page(1),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
    return FocusGroup.row(
      itemCount: widget.message == null ? count : 0,
      trailing: ends,
      child: row,
    );
  }
}
