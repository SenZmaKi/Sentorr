import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Marks an independent vertical navigation column (such as the app rail, a
/// section sidebar, or a page pane) for [ColumnFocusTraversalPolicy].
///
/// Directional Up/Down stays strictly inside the focused column instead of
/// jumping diagonally into neighboring columns, while Left/Right crosses into
/// the adjacent column at the item matching the current vertical screen height.
class FocusColumn extends StatefulWidget {
  const FocusColumn({super.key, this.stackedRows = false, required this.child});

  /// True when controls in this column form a single vertical list of rows
  /// (rails and settings panes) rather than a 2D card grid, so Up/Down always
  /// steps to the adjacent row even when controls sit on opposite edges.
  final bool stackedRows;
  final Widget child;

  static FocusColumnState? maybeOf(BuildContext context) {
    final element = context
        .getElementForInheritedWidgetOfExactType<_FocusColumnScope>();
    return (element?.widget as _FocusColumnScope?)?.column;
  }

  @override
  State<FocusColumn> createState() => FocusColumnState();
}

class FocusColumnState extends State<FocusColumn> {
  bool get stackedRows => widget.stackedRows;

  Rect? get globalRect {
    if (!mounted) return null;
    final obj = context.findRenderObject();
    if (obj is! RenderBox || !obj.hasSize || !obj.attached) return null;
    return obj.localToGlobal(Offset.zero) & obj.size;
  }

  @override
  Widget build(BuildContext context) =>
      _FocusColumnScope(column: this, child: widget.child);
}

class _FocusColumnScope extends InheritedWidget {
  const _FocusColumnScope({required this.column, required super.child});

  final FocusColumnState column;

  @override
  bool updateShouldNotify(_FocusColumnScope oldWidget) =>
      column != oldWidget.column;
}

/// Column-aware directional focus policy for multi-pane TV and desktop shells.
class ColumnFocusTraversalPolicy extends ReadingOrderTraversalPolicy {
  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final currentCtx = currentNode.context;
    if (currentCtx == null || !currentCtx.mounted) {
      return super.inDirection(currentNode, direction);
    }
    final currentCol = FocusColumn.maybeOf(currentCtx);
    final scope = currentNode.enclosingScope;
    if (currentCol == null || scope == null) {
      return super.inDirection(currentNode, direction);
    }

    final byColumn = <FocusColumnState, List<FocusNode>>{};
    for (final node in scope.traversalDescendants) {
      if (!_isUsable(node)) continue;
      final col = FocusColumn.maybeOf(node.context!);
      if (col == null) continue;
      (byColumn[col] ??= <FocusNode>[]).add(node);
    }

    final colNodes = [
      for (final n in byColumn[currentCol] ?? const <FocusNode>[])
        if (n != currentNode) n,
    ];

    if (direction == TraversalDirection.up ||
        direction == TraversalDirection.down) {
      return _moveVertically(
        currentNode,
        colNodes,
        down: direction == TraversalDirection.down,
        stackedRows: currentCol.stackedRows,
      );
    }

    return _moveHorizontally(
      currentNode,
      currentCol,
      colNodes,
      byColumn,
      right: direction == TraversalDirection.right,
    );
  }

  static bool _isUsable(FocusNode node) {
    final ctx = node.context;
    if (ctx == null || !ctx.mounted || !node.canRequestFocus) return false;
    final obj = ctx.findRenderObject();
    if (obj is! RenderBox || !obj.hasSize || !obj.attached) return false;
    return obj.size.width > 0 && obj.size.height > 0;
  }

  static bool _sameRow(Rect a, Rect b) {
    final overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
    final minHeight = math.min(a.height, b.height);
    return minHeight > 0 && overlap >= minHeight * 0.4;
  }

  static bool _overlapsHorizontally(Rect a, Rect b) =>
      math.min(a.right, b.right) - math.max(a.left, b.left) > 1;

  static bool _overlapsVertically(Rect a, Rect b) =>
      math.min(a.bottom, b.bottom) - math.max(a.top, b.top) > 4;

  static double _horizontalDistance(Rect from, Rect to) {
    final gap = to.left > from.right
        ? to.left - from.right
        : (from.left > to.right ? from.left - to.right : 0.0);
    return gap + (to.center.dx - from.center.dx).abs() * 0.05;
  }

  static bool _moveVertically(
    FocusNode currentNode,
    List<FocusNode> colNodes, {
    required bool down,
    required bool stackedRows,
  }) {
    final cur = currentNode.rect;
    final candidates = [
      for (final n in colNodes)
        if (!_sameRow(cur, n.rect) &&
            (down
                ? n.rect.center.dy > cur.center.dy
                : n.rect.center.dy < cur.center.dy))
          n,
    ];
    if (candidates.isEmpty) {
      _scrollToBoundary(currentNode, top: !down);
      return false;
    }

    if (!stackedRows) {
      final inBand = [
        for (final n in candidates)
          if (_overlapsHorizontally(cur, n.rect)) n,
      ];
      if (inBand.isNotEmpty) {
        inBand.sort((a, b) {
          final primary = down
              ? a.rect.top.compareTo(b.rect.top)
              : b.rect.bottom.compareTo(a.rect.bottom);
          if (primary != 0) return primary;
          return (a.rect.center.dx - cur.center.dx).abs().compareTo(
            (b.rect.center.dx - cur.center.dx).abs(),
          );
        });
        inBand.first.requestFocus();
        return true;
      }
    }

    FocusNode anchor = candidates.first;
    for (final n in candidates.skip(1)) {
      if (down
          ? n.rect.top < anchor.rect.top
          : n.rect.bottom > anchor.rect.bottom) {
        anchor = n;
      }
    }
    final row = [
      for (final n in candidates)
        if (_sameRow(anchor.rect, n.rect)) n,
    ];
    row.sort(
      (a, b) => _horizontalDistance(
        cur,
        a.rect,
      ).compareTo(_horizontalDistance(cur, b.rect)),
    );
    row.first.requestFocus();
    return true;
  }

  static bool _moveHorizontally(
    FocusNode currentNode,
    FocusColumnState currentCol,
    List<FocusNode> colNodes,
    Map<FocusColumnState, List<FocusNode>> byColumn, {
    required bool right,
  }) {
    final cur = currentNode.rect;
    final sameColumnNeighbors = [
      for (final n in colNodes)
        if ((currentCol.stackedRows
                ? _sameRow(cur, n.rect)
                : _overlapsVertically(cur, n.rect)) &&
            (right
                ? n.rect.center.dx > cur.center.dx + 4 &&
                      n.rect.left >= cur.left - 1
                : n.rect.center.dx < cur.center.dx - 4 &&
                      n.rect.right <= cur.right + 1))
          n,
    ];
    if (sameColumnNeighbors.isNotEmpty) {
      sameColumnNeighbors.sort((a, b) {
        final gapA = right
            ? math.max(0.0, a.rect.left - cur.right)
            : math.max(0.0, cur.left - a.rect.right);
        final gapB = right
            ? math.max(0.0, b.rect.left - cur.right)
            : math.max(0.0, cur.left - b.rect.right);
        final cmp = gapA.compareTo(gapB);
        if (cmp != 0) return cmp;
        final dyCmp = (a.rect.center.dy - cur.center.dy).abs().compareTo(
          (b.rect.center.dy - cur.center.dy).abs(),
        );
        if (dyCmp != 0) return dyCmp;
        return right
            ? a.rect.center.dx.compareTo(b.rect.center.dx)
            : b.rect.center.dx.compareTo(a.rect.center.dx);
      });
      sameColumnNeighbors.first.requestFocus();
      return true;
    }

    // Cross into the immediately adjacent column at the matching Y position.
    if (!byColumn.containsKey(currentCol)) {
      byColumn[currentCol] = [currentNode];
    }
    final columns = byColumn.keys.toList()
      ..sort(
        (a, b) => _columnCenterX(
          a,
          byColumn[a]!,
        ).compareTo(_columnCenterX(b, byColumn[b]!)),
      );
    final idx = columns.indexOf(currentCol);
    final targetIdx = right ? idx + 1 : idx - 1;
    if (targetIdx < 0 || targetIdx >= columns.length) return false;

    final targetCol = columns[targetIdx];
    final candidates = byColumn[targetCol];
    if (candidates == null || candidates.isEmpty) return false;

    final visible = _visibleInColumn(targetCol, candidates);
    double verticalScore(Rect r) {
      final y = cur.center.dy;
      final gap = y < r.top ? r.top - y : (y > r.bottom ? y - r.bottom : 0.0);
      return gap + (r.center.dy - y).abs() * 0.1;
    }

    FocusNode bestAnchor = visible.first;
    var bestScore = verticalScore(bestAnchor.rect);
    for (final n in visible.skip(1)) {
      final score = verticalScore(n.rect);
      if (score < bestScore) {
        bestScore = score;
        bestAnchor = n;
      }
    }

    final row = [
      for (final n in visible)
        if (_sameRow(bestAnchor.rect, n.rect)) n,
    ];
    row.sort(
      (a, b) => right
          ? a.rect.left.compareTo(b.rect.left)
          : b.rect.right.compareTo(a.rect.right),
    );
    row.first.requestFocus();
    return true;
  }

  static double _columnCenterX(FocusColumnState col, List<FocusNode> nodes) {
    final rect = col.globalRect;
    if (rect != null) return rect.center.dx;
    return nodes.first.rect.center.dx;
  }

  static List<FocusNode> _visibleInColumn(
    FocusColumnState col,
    List<FocusNode> nodes,
  ) {
    final colRect = col.globalRect;
    if (colRect == null) return nodes;
    final centerVisible = [
      for (final n in nodes)
        if (n.rect.center.dy >= colRect.top &&
            n.rect.center.dy <= colRect.bottom &&
            n.rect.right > colRect.left &&
            n.rect.left < colRect.right)
          n,
    ];
    if (centerVisible.isNotEmpty) return centerVisible;
    final overlapping = [
      for (final n in nodes)
        if (n.rect.overlaps(colRect)) n,
    ];
    return overlapping.isNotEmpty ? overlapping : nodes;
  }

  static void _scrollToBoundary(FocusNode node, {required bool top}) {
    final ctx = node.context;
    if (ctx == null || !ctx.mounted) return;
    final scrollable = Scrollable.maybeOf(ctx, axis: Axis.vertical);
    if (scrollable == null) return;
    final pos = scrollable.position;
    final target = top ? pos.minScrollExtent : pos.maxScrollExtent;
    if ((pos.pixels - target).abs() <= 0.5) return;
    pos.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }
}
