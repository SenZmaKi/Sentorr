import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../shared/theme/tokens.dart';
import '../motion.dart';
import 'focus_item.dart';

/// How far down its page a focused control settles, leaving what comes next
/// in view beneath it.
const _settle = 0.35;

/// Scrolls the control at [context] into view, each axis on its own terms.
/// Along a row it moves only as far as keeps a neighbour in sight. Down a
/// page it settles a third of the way, taking its whole shelf, header and
/// all, so moving along a row never moves the page.
void revealFocused(BuildContext context) {
  final item = FocusItemState.maybeOf(context);
  final shelf = item?.group?.shelf;
  final target = context.findRenderObject();
  if (target == null || !target.attached) return;
  var scrollable = Scrollable.maybeOf(context);
  while (scrollable != null) {
    final position = scrollable.position;
    final inner = scrollable.context;
    if (position.hasContentDimensions && position.hasViewportDimension) {
      if (position.axis == Axis.horizontal) {
        final tile = item?.context.findRenderObject();
        _alongRow(context, position, tile ?? target);
      } else {
        final row = shelf?.findRenderObject();
        final fits =
            row is RenderBox &&
            _contains(row, inner) == false &&
            row.size.height <= position.viewportDimension;
        _downPage(context, position, fits ? row : target);
      }
    }
    scrollable = Scrollable.maybeOf(inner);
  }
}

/// Whether [row] is around the scrollable at [inner] rather than in it.
bool _contains(RenderObject row, BuildContext inner) {
  RenderObject? at = inner.findRenderObject();
  while (at != null) {
    if (at == row) return true;
    at = at.parent;
  }
  return false;
}

double? _offsetOf(RenderObject target, double alignment) {
  final viewport = RenderAbstractViewport.maybeOf(target);
  return viewport?.getOffsetToReveal(target, alignment).offset;
}

void _alongRow(
  BuildContext context,
  ScrollPosition position,
  RenderObject target,
) {
  final start = _offsetOf(target, 0), end = _offsetOf(target, 1);
  if (start == null || end == null) return;
  // Room for the edge of the next tile.
  final spare = (start - end) / 2;
  final peek = math.max(0.0, math.min(Space.s64, spare));
  _scrollTo(
    context,
    position,
    position.pixels.clamp(end + peek, math.max(end + peek, start - peek)),
  );
}

void _downPage(
  BuildContext context,
  ScrollPosition position,
  RenderObject target,
) {
  final offset = _offsetOf(target, _settle);
  if (offset != null) _scrollTo(context, position, offset);
}

void _scrollTo(BuildContext context, ScrollPosition position, double offset) {
  final to = offset.clamp(position.minScrollExtent, position.maxScrollExtent);
  if ((to - position.pixels).abs() < 1) return;
  if (reduceMotion(context)) {
    position.jumpTo(to);
  } else {
    position.animateTo(to, duration: Motion.focus, curve: Motion.enter);
  }
}
