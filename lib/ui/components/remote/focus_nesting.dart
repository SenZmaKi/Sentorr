import 'package:flutter/widgets.dart';

import '../../shared/theme/tokens.dart';
import 'focus_group.dart';
import 'focus_targets.dart';

/// The control [node] is on, e.g. the card a link is part of, or null.
FocusNode? _containerOf(FocusNode node) =>
    node.ancestors.where(isFocusTarget).firstOrNull;

/// [node], or the outermost control it is on.
FocusNode outermostOf(FocusNode node) =>
    node.ancestors.where(isFocusTarget).lastOrNull ?? node;

/// Those of [nodes] that are not on another of them.
List<FocusNode> outermost(Iterable<FocusNode> nodes) {
  final all = nodes.toSet();
  return [
    for (final n in all)
      if (!n.ancestors.any(all.contains)) n,
  ];
}

/// Whether Left and Right from [node] belong to the row or grid it is in.
bool isTile(FocusNode node) =>
    groupsAround(node).any((g) => g.keepsSideways && g.itemOf(node) != null);

/// Tall enough that what is on it reads as beneath its top, not beside it.
bool _tall(FocusNode node) =>
    focusRect(node).height >= ControlHeights.touch * 4;

/// Where a press goes among controls that hold others, such as a hero around
/// its Play button. From outside only the outer one is found; what is on it
/// is then reached from it:
///
/// - with Down when it is a tile or tall, and Up from the top one leaves;
/// - with Right when it is not a tile, and in a short one, such as a line of
///   a list, Left from the first one leaves.
///
/// Null when the press goes on past [outermostOf] it.
FocusNode? nextNested(FocusNode node, TraversalDirection direction) {
  final tile = isTile(node);
  final on = outermost(node.traversalDescendants.where(isFocusTarget));
  if (on.isNotEmpty) {
    if (direction == TraversalDirection.down && (tile || _tall(node))) {
      return _firstOn(focusRect(node), on);
    }
    if (direction == TraversalDirection.right && !tile) {
      final r = focusRect(node);
      final edge = Rect.fromLTRB(r.left, r.top, r.left, r.bottom);
      return nextInDirection(edge, on, direction);
    }
  }
  var at = node;
  for (
    var container = _containerOf(at);
    container != null;
    container = _containerOf(at)
  ) {
    final others = outermost(
      container.traversalDescendants.where(isFocusTarget),
    ).where((n) => n != at);
    final next = nextInDirection(
      focusRect(at),
      others,
      direction,
      levelOnly:
          direction == TraversalDirection.left ||
          direction == TraversalDirection.right,
    );
    if (next != null) return next;
    final down = tile || _tall(container);
    if (direction == (down ? TraversalDirection.up : TraversalDirection.left)) {
      return container;
    }
    at = container;
  }
  return null;
}

/// The first of the lower half's controls, where actions and names are,
/// else of them all. Up goes back to any above.
FocusNode? _firstOn(Rect rect, List<FocusNode> on) {
  final lower = on.where((n) => focusRect(n).center.dy >= rect.center.dy);
  final among = lower.isEmpty ? on : lower;
  final top = firstInReading(among);
  if (top == null) return null;
  final line = focusRect(top);
  return among
      .where((n) => focusRect(n).top < line.bottom)
      .reduce((a, b) => focusRect(b).left < focusRect(a).left ? b : a);
}
