import 'package:flutter/widgets.dart';

import '../interactive.dart';

/// Whether a remote can land on [node]: laid out, enabled, and a control
/// rather than a wrapper listening around other controls.
bool isFocusTarget(FocusNode node) {
  if (node is FocusScopeNode || node.skipTraversal || !node.canRequestFocus) {
    return false;
  }
  final context = node.context;
  if (context == null || !context.mounted || focusRect(node).isEmpty) {
    return false;
  }
  return Interactive.owns(node) || node.traversalDescendants.isEmpty;
}

/// Where [node] is in the window; empty when it is not laid out, as for a
/// tile kept alive outside its list.
Rect focusRect(FocusNode node) {
  final context = node.context;
  if (context == null || !context.mounted) return Rect.zero;
  return layoutRect(context);
}

/// Where [context]'s box is in the window, or empty.
Rect layoutRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return Rect.zero;
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  return rect.isFinite ? rect : Rect.zero;
}

/// The scope of the route [node] is in, past scopes within the route.
FocusScopeNode? routeScopeOf(FocusNode node) {
  final context = node.context;
  if (context == null || !context.mounted) return null;
  final stop = Navigator.maybeOf(context)?.focusNode;
  FocusScopeNode? scope = node is FocusScopeNode ? node : null;
  for (final ancestor in node.ancestors) {
    if (ancestor == stop) break;
    // The root scope belongs to no route.
    if (ancestor is FocusScopeNode && ancestor.parent != null) scope = ancestor;
  }
  return scope;
}

/// The scope around [context] itself.
FocusScopeNode? scopeAround(BuildContext context) => Focus.maybeOf(
  context,
  scopeOk: true,
  createDependency: false,
)?.nearestScope;

/// The topmost, then leftmost, of [nodes].
FocusNode? firstInReading(Iterable<FocusNode> nodes) {
  FocusNode? first;
  Rect? best;
  for (final node in nodes) {
    final rect = focusRect(node);
    if (best == null ||
        rect.top < best.top - 1 ||
        ((rect.top - best.top).abs() <= 1 && rect.left < best.left)) {
      first = node;
      best = rect;
    }
  }
  return first;
}

/// The one of [nodes] closest to [rect], whichever way it lies.
FocusNode? closestTo(Rect rect, Iterable<FocusNode> nodes) =>
    _least(nodes, (r) => (r.center - rect.center).distanceSquared);

/// The one of [nodes] a press of [direction] goes to from [from].
///
/// Up and down go to the next line of controls, however far along it is, so
/// no line is skipped; along that line, to what is most nearly in line.
/// Left and right prefer what is level with [from]; [levelOnly] refuses
/// anything else.
FocusNode? nextInDirection(
  Rect from,
  Iterable<FocusNode> nodes,
  TraversalDirection direction, {
  bool levelOnly = false,
}) {
  final vertical =
      direction == TraversalDirection.up ||
      direction == TraversalDirection.down;
  final forward =
      direction == TraversalDirection.down ||
      direction == TraversalDirection.right;
  double near(Rect r) => switch (direction) {
    TraversalDirection.down => r.top - from.bottom,
    TraversalDirection.up => from.top - r.bottom,
    TraversalDirection.right => r.left - from.right,
    TraversalDirection.left => from.left - r.right,
  };
  bool ahead(Rect r) {
    final center = vertical ? r.center.dy : r.center.dx;
    final edge = vertical
        ? (forward ? from.bottom : from.top)
        : (forward ? from.right : from.left);
    return forward ? center >= edge - 1 : center <= edge + 1;
  }

  // How far apart they are across the direction of travel; 0 when in line.
  double across(Rect r) {
    final gap = vertical
        ? (r.left > from.left ? r.left - from.right : from.left - r.right)
        : (r.top > from.top ? r.top - from.bottom : from.top - r.bottom);
    return gap < 0 ? 0 : gap;
  }

  double offCentre(Rect r) => vertical
      ? (r.center.dx - from.center.dx).abs()
      : (r.center.dy - from.center.dy).abs();

  var candidates = [
    for (final n in nodes)
      if (ahead(focusRect(n))) n,
  ];
  if (candidates.isEmpty) return null;
  if (vertical) {
    final first = focusRect(_least(candidates, near)!);
    candidates = [
      for (final n in candidates)
        if (focusRect(n) case final r
            when forward ? r.top < first.bottom : r.bottom > first.top)
          n,
    ];
  }
  final level = candidates.where((n) => across(focusRect(n)) == 0);
  if (level.isNotEmpty) {
    return _least(level, (r) => near(r) * 1000 + offCentre(r));
  }
  if (levelOnly) return null;
  return _least(candidates, (r) => across(r) * 1000 + near(r));
}

FocusNode? _least(Iterable<FocusNode> nodes, double Function(Rect r) cost) {
  FocusNode? least;
  var best = double.infinity;
  for (final node in nodes) {
    final c = cost(focusRect(node));
    if (least == null || c < best) {
      least = node;
      best = c;
    }
  }
  return least;
}
