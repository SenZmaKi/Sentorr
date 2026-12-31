import 'package:flutter/widgets.dart';

import 'focus_chase.dart';
import 'focus_item.dart';
import 'focus_targets.dart';

/// What a group made of a press.
enum GroupMove {
  /// Focus moved, or will once the item it goes to is built.
  moved,

  /// The end of a row: the press goes nowhere.
  stopped,

  /// Past the group's edge, for whatever surrounds it to answer.
  left,
}

enum _Kind { region, row, column, grid }

/// Controls a TV remote treats as one: presses stay among them while there
/// is one that way, and coming back finds the one last focused.
///
/// The plain group holds any controls, such as a toolbar or one pane of two.
/// Rows, columns and grids know their [itemCount] and mark each item with a
/// [FocusItem], so they reach items a lazy list has not built yet:
///
/// - a row keeps Left and Right, stopping at its end; Left from its first
///   item goes to the navigation rail;
/// - a column keeps Up and Down;
/// - a grid keeps all four until its first row, last row or first column.
///
/// It adds no render object, so it may wrap slivers. Inert without a remote.
class FocusGroup extends StatefulWidget {
  const FocusGroup({super.key, required this.child})
    : _kind = _Kind.region,
      itemCount = 0,
      columns = 1,
      trailing = false,
      entry = null;

  /// [Shelf] already is one.
  const FocusGroup.row({
    super.key,
    required this.itemCount,
    this.trailing = false,
    this.entry,
    required this.child,
  }) : _kind = _Kind.row,
       columns = 1;

  const FocusGroup.column({
    super.key,
    required this.itemCount,
    this.entry,
    required this.child,
  }) : _kind = _Kind.column,
       trailing = false,
       columns = 1;

  const FocusGroup.grid({
    super.key,
    required this.itemCount,
    required this.columns,
    this.entry,
    required this.child,
  }) : _kind = _Kind.grid,
       trailing = false;

  final _Kind _kind;

  /// How many items there are, built or not.
  final int itemCount;

  /// Items in each row of a grid.
  final int columns;

  /// Whether the last item is a control after a row's tiles rather than one
  /// of them, e.g. "See all". Right reaches it, once the tiles before it
  /// have loaded; Up and Down go to a tile instead.
  final bool trailing;

  /// The item to enter at whichever was last focused, e.g. the selected tab.
  final int? entry;
  final Widget child;

  @override
  State<FocusGroup> createState() => FocusGroupState();
}

class FocusGroupState extends State<FocusGroup> {
  final _items = <int, FocusItemState>{};
  late final _chase = FocusChase(this);

  FocusNode? _lastNode;
  int? _last;
  Object? _lastId;

  static FocusGroupState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<FocusGroupState>();

  FocusGroupState? get parent => maybeOf(context);
  bool get indexed => widget._kind != _Kind.region;

  /// The whole row, when that is what the page should scroll to.
  BuildContext? get shelf => widget._kind == _Kind.row ? context : null;

  int get count => widget.itemCount;

  /// Whether Left and Right from its items go to others of them.
  bool get keepsSideways =>
      widget._kind == _Kind.row || widget._kind == _Kind.grid;

  int get _tiles => widget.trailing ? count - 1 : count;
  bool isTrailing(FocusNode node) =>
      widget.trailing && itemOf(node)?.widget.index == _tiles;

  /// Whether any tile built so far takes focus.
  bool get hasTiles => _items.values.any(
    (i) => i.widget.index < _tiles && i.laidOut && i.target != null,
  );

  /// Items per step along [axis].
  int get columns => widget.columns;
  Axis get axis => widget._kind == _Kind.row ? Axis.horizontal : Axis.vertical;
  Iterable<FocusItemState> get items => _items.values;
  FocusItemState? itemAt(int index) => _items[index];

  void add(FocusItemState item) => _items[item.widget.index] = item;
  void remove(FocusItemState item, int index) {
    if (_items[index] == item) _items.remove(index);
  }

  /// The item of this group [node] is in; null for others of its controls,
  /// e.g. an action in a shelf's header.
  FocusItemState? itemOf(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted) return null;
    var item = FocusItemState.maybeOf(context);
    while (item != null && item.group != this) {
      item = FocusItemState.maybeOf(item.context);
    }
    return item;
  }

  bool holds(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted) return false;
    for (var g = maybeOf(context); g != null; g = g.parent) {
      if (g == this) return true;
    }
    return false;
  }

  /// Remembers [node], in this group, as where to come back to.
  void note(FocusNode node) {
    _lastNode = node;
    final item = itemOf(node);
    if (item == null) return;
    _last = item.widget.index;
    _lastId = item.widget.id;
    item.note(node);
  }

  /// Answers a press from [node], in one of this group's items. [others]
  /// are the targets around it.
  GroupMove move(
    FocusNode node,
    TraversalDirection direction,
    Iterable<FocusNode> others,
  ) {
    final item = itemOf(node)!;
    final within = nextInDirection(
      focusRect(node),
      others.where((n) => itemOf(n) == item),
      direction,
      levelOnly: true,
    );
    if (within == null) {
      return _step(_chase.pending ?? item.widget.index, direction);
    }
    within.requestFocus();
    return GroupMove.moved;
  }

  GroupMove _step(int at, TraversalDirection direction) {
    GroupMove go(int index) => _go(index) ? GroupMove.moved : GroupMove.stopped;
    final forward =
        direction == TraversalDirection.right ||
        direction == TraversalDirection.down;
    final sideways =
        direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    switch (widget._kind) {
      case _Kind.region:
        return GroupMove.left;
      case _Kind.row || _Kind.column:
        if (sideways != (axis == Axis.horizontal)) return GroupMove.left;
        final by = forward ? 1 : -1;
        for (var i = at + by; i >= 0 && i < count; i += by) {
          if (forward && widget.trailing && i == _tiles) {
            // More tiles may be on their way.
            final before = _items[i - 1];
            if (before == null || !before.laidOut || before.target == null) {
              return GroupMove.stopped;
            }
          }
          // Past anything that takes no focus, e.g. a placeholder.
          if (_go(i)) return GroupMove.moved;
        }
        return widget._kind == _Kind.row && forward
            ? GroupMove.stopped
            : GroupMove.left;
      case _Kind.grid:
        final column = at % columns;
        if (sideways) {
          if (!forward) return column == 0 ? GroupMove.left : go(at - 1);
          return column == columns - 1 || at + 1 >= count
              ? GroupMove.stopped
              : go(at + 1);
        }
        if (!forward) return at < columns ? GroupMove.left : go(at - columns);
        if (at ~/ columns >= (count - 1) ~/ columns) return GroupMove.left;
        // A short last row answers with its last item.
        return go((at + columns).clamp(0, count - 1));
    }
  }

  /// Focuses item [index], building it first if need be. False when it
  /// takes no focus.
  bool _go(int index) {
    final item = _items[index];
    if (item == null || !item.laidOut) {
      _chase.start(index);
      return true;
    }
    final node = item.target;
    if (node == null) return false;
    _chase.stop();
    node.requestFocus();
    return true;
  }

  /// Focuses where the group was left, or its [FocusGroup.entry]. False
  /// when there is nothing to return to.
  bool enter() {
    if (!indexed) {
      final last = _lastNode;
      if (last == null || !isFocusTarget(last) || !holds(last)) return false;
      last.requestFocus();
      return true;
    }
    if (count == 0) return false;
    final entry = widget.entry;
    if (entry != null && entry < count) return _go(entry);
    final last = _last;
    if (last == null) return false;
    if (_lastId != null) {
      final moved = _withId(_lastId!);
      if (moved != null) return _go(moved);
      // Other content altogether: start afresh.
      final there = _items[last];
      if (there != null || last >= count) return false;
    }
    return last < count && _go(last);
  }

  /// Focuses the first item that can be, for a group reached by its header.
  bool enterFirst() {
    final shown = _items.values.where((i) => i.laidOut).toList()
      ..sort((a, b) => a.widget.index.compareTo(b.widget.index));
    for (final item in shown) {
      final node = item.target;
      if (node == null) continue;
      node.requestFocus();
      return true;
    }
    return false;
  }

  /// Focuses what took the place of an item that went.
  bool recover() {
    if (!indexed || count == 0) return false;
    final last = _last;
    if (last == null) return false;
    final moved = _lastId == null ? null : _withId(_lastId!);
    final at = moved ?? last.clamp(0, _tiles == 0 ? 0 : _tiles - 1);
    for (var i = at; i >= 0; i--) {
      if (_go(i)) return true;
    }
    return false;
  }

  int? _withId(Object id) {
    for (final MapEntry(:key, :value) in _items.entries) {
      if (value.widget.id == id) return key;
    }
    return null;
  }

  /// The focused item is now at [index]: goes on showing it there.
  void itemMoved(int index) {
    _last = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (_items[index]?.focused ?? false)) _chase.start(index);
    });
  }

  /// The focused item's place was taken by another: goes after it.
  void follow(Object id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final to = _withId(id);
      if (to != null) _go(to);
    });
  }

  @override
  void dispose() {
    _chase.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Groups around [node], innermost first.
Iterable<FocusGroupState> groupsAround(FocusNode node) sync* {
  final context = node.context;
  if (context == null || !context.mounted) return;
  for (var g = FocusGroupState.maybeOf(context); g != null; g = g.parent) {
    yield g;
  }
}
