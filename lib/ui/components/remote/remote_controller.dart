import 'package:flutter/widgets.dart';

import '../../shared/theme/tokens.dart';
import '../interactive.dart';
import '../motion.dart';
import 'focus_group.dart';
import 'focus_nesting.dart';
import 'focus_rail.dart';
import 'focus_reveal.dart';
import 'focus_targets.dart';
import 'page_focus.dart';

/// Decides where each press of a TV remote goes, and brings focus back when
/// what had it goes away. One per app, provided by [RemoteHost].
class RemoteController {
  RemoteController() {
    FocusManager.instance.addListener(_changed);
  }

  final pages = <PageFocusState>[];
  final rails = <FocusRailState>[];

  /// The rail item just chosen, whose page may take focus from it.
  FocusNode? get handedOver => _handedOver;
  FocusNode? _handedOver;

  FocusNode? _current;
  bool _recovering = false;

  /// Up and down moves that can be retraced: where from, and where to.
  final _trail = <(FocusNode, FocusNode, TraversalDirection)>[];

  static RemoteController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RemoteScope>()?.controller;

  void dispose() => FocusManager.instance.removeListener(_changed);

  void _changed() {
    final node = FocusManager.instance.primaryFocus;
    final before = _current;
    if (node == before) return;
    if (node == null || node is FocusScopeNode) return _recover();
    final context = node.context;
    if (context == null || !context.mounted) return;
    // Its item went, and Flutter fell back on something focused earlier.
    if (before != null &&
        before.context?.mounted != true &&
        _pageOf(node)?.recoverIn(before) == true) {
      _current = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
      return;
    }
    _current = node;
    for (final group in groupsAround(node)) {
      group.note(node);
    }
    _pageOf(node)?.note(node);
    // An [Interactive] shows itself.
    if (!Interactive.owns(node)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) revealFocused(context);
      });
    }
  }

  /// Nothing has focus: once the frame settles, and unless something took
  /// it meanwhile, the page finds what is left of what did.
  void _recover() {
    if (_recovering) return;
    _recovering = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _recovering = false;
        final node = FocusManager.instance.primaryFocus;
        if (node is! FocusScopeNode) return;
        final page = _activePage(routeScopeOf(node));
        if (page != null && page.visited) page.enter();
      })
      ..scheduleFrame();
  }

  PageFocusState? _pageOf(FocusNode node) =>
      PageFocusState.maybeOf(node.context!);

  PageFocusState? _activePage(FocusScopeNode? route) => route == null
      ? null
      : pages
            .where((p) => p.active && p.reachable && p.route == route)
            .lastOrNull;

  void handOver() {
    _handedOver = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        final node = FocusManager.instance.primaryFocus;
        if (node == null || node != _handedOver) return;
        _activePage(routeScopeOf(node))?.enter();
      })
      ..scheduleFrame();
  }

  /// Answers a press; false when it goes nowhere.
  bool move(FocusNode node, TraversalDirection direction) {
    _handedOver = null;
    for (final page in pages) {
      page.settled();
    }
    final route = routeScopeOf(node);
    if (route == null) return false;
    if (node is FocusScopeNode) return _begin(route);

    final rail = rails.where((r) => r.route == route).firstOrNull;
    if (rail != null && rail.holds(node)) {
      if (direction == TraversalDirection.left) return false;
      if (direction == TraversalDirection.right) {
        return _activePage(route)?.enterAnyhow() ?? false;
      }
      return _request(
        nextInDirection(
          focusRect(node),
          rail.targets.where((n) => n != node),
          direction,
        ),
      );
    }
    return _within(node, direction, route, rail) ||
        _scrollOn(node, direction, route, rail);
  }

  /// A press with nothing focused lands on the page.
  bool _begin(FocusScopeNode route) {
    if (_activePage(route)?.enterAnyhow() ?? false) return true;
    return _request(
      firstInReading(route.traversalDescendants.where(isFocusTarget)),
    );
  }

  bool _within(
    FocusNode node,
    TraversalDirection direction,
    FocusScopeNode route,
    FocusRailState? rail,
  ) {
    final nested = nextNested(node, direction);
    if (nested != null) return _land(node, nested);
    final outer = outermostOf(node);
    final from = focusRect(outer), page = _pageAround(outer);
    final vertical =
        direction == TraversalDirection.up ||
        direction == TraversalDirection.down;
    for (
      FocusScopeNode? scope = node.nearestScope;
      scope != null;
      scope = scope == route ? null : scope.enclosingScope
    ) {
      var nodes = outermost([
        for (final n in scope.traversalDescendants)
          if (isFocusTarget(n) && !(rail?.holds(n) ?? false)) n,
      ]).where((n) => n != outer).toList();
      if (vertical) {
        nodes = nodes.where((n) => !_passedOver(n, outer)).toList();
      }
      var levelOnly = false;
      for (final group in groupsAround(outer)) {
        if (!group.indexed || group.itemOf(outer) == null) {
          final next = nextInDirection(
            from,
            nodes.where(group.holds),
            direction,
          );
          if (next != null) return _land(node, next);
          nodes = nodes.where((n) => !group.holds(n)).toList();
          continue;
        }
        switch (group.move(outer, direction, nodes)) {
          case GroupMove.moved:
            return true;
          case GroupMove.stopped:
            return false;
          case GroupMove.left:
            // Out of a row goes to what is beside it, else the rail.
            levelOnly = true;
            nodes = nodes.where((n) => group.itemOf(n) == null).toList();
        }
      }
      if (vertical) {
        if (_retrace(node, direction, nodes)) return true;
        final same = nodes.where((n) => _pageAround(n) == page);
        final next =
            nextInDirection(from, same, direction) ??
            nextInDirection(from, nodes, direction);
        if (next != null) {
          _trail.add((node, next, direction));
          return _land(node, next);
        }
      } else {
        final next = nextInDirection(
          from,
          nodes.where((n) => _besides(n, from, page)),
          direction,
          levelOnly: levelOnly,
        );
        if (next != null) return _land(node, next);
        if (direction == TraversalDirection.left && (rail?.enter() ?? false)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Whether [node] ends a row that has tiles to land on instead, for a
  /// press from [outer] in another.
  bool _passedOver(FocusNode node, FocusNode outer) =>
      groupsAround(node)
          .any((g) => !g.holds(outer) && g.isTrailing(node) && g.hasTiles);

  /// Whether [node] is beside [from]: level with it, or in another pane.
  /// What is merely off to one side further down its own page is not.
  bool _besides(FocusNode node, Rect from, ScrollableState? page) {
    final rect = focusRect(node);
    if (rect.bottom > from.top && rect.top < from.bottom) return true;
    return _pageAround(node) != page;
  }

  ScrollableState? _pageAround(FocusNode node) =>
      Scrollable.maybeOf(node.context!, axis: Axis.vertical);

  /// Up undoes Down, and Down Up, back to exactly where it came from.
  bool _retrace(
    FocusNode node,
    TraversalDirection direction,
    List<FocusNode> nodes,
  ) {
    if (_trail.isEmpty) return false;
    final (from, to, went) = _trail.last;
    if (to != node) {
      _trail.clear();
      return false;
    }
    if (went == direction) return false;
    _trail.removeLast();
    final outer = outermostOf(from);
    // Rows are climbed tile by tile, not by what is on them.
    return nodes.contains(outer) && _request(isTile(from) ? outer : from);
  }

  /// Lands on [next], or where its group was left when coming from outside.
  bool _land(FocusNode node, FocusNode next) {
    for (final group in groupsAround(next)) {
      if (group.holds(node)) {
        // From a shelf's header down to its tiles.
        final tiles = group.itemOf(node) == null && group.itemOf(next) != null;
        if (tiles && group.enter()) return true;
        break;
      }
      if (group.enter()) return true;
      if (group.indexed && group.itemOf(next) == null && group.enterFirst()) {
        return true;
      }
    }
    return _request(next);
  }

  bool _request(FocusNode? node) {
    node?.requestFocus();
    return node != null;
  }

  /// Nothing further that way yet: scrolls on, as far as keeps [node] in
  /// view, and looks again among what that built.
  bool _scrollOn(
    FocusNode node,
    TraversalDirection direction,
    FocusScopeNode route,
    FocusRailState? rail,
  ) {
    if (direction == TraversalDirection.left ||
        direction == TraversalDirection.right) {
      return false;
    }
    final context = node.context!;
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    if (scrollable == null) return false;
    final position = scrollable.position;
    final view = layoutRect(scrollable.context), at = focusRect(node);
    final down = direction == TraversalDirection.down;
    final room = down
        ? at.top - view.top - Space.s32
        : view.bottom - at.bottom - Space.s32;
    final to = (position.pixels + (down ? room : -room)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (room <= 0 || (to - position.pixels).abs() < 1) return false;
    void look() {
      if (node.hasPrimaryFocus && context.mounted) {
        _within(node, direction, route, rail);
      }
    }

    if (reduceMotion(context)) {
      position.jumpTo(to);
      WidgetsBinding.instance.addPostFrameCallback((_) => look());
    } else {
      position
          .animateTo(to, duration: Motion.focus, curve: Motion.enter)
          .then((_) => look());
    }
    return true;
  }
}

class RemoteScope extends InheritedWidget {
  const RemoteScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final RemoteController controller;

  @override
  bool updateShouldNotify(RemoteScope old) => old.controller != controller;
}
