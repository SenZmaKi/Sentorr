import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/remote/focus_group.dart' show FocusGroupState;
import '../../components/remote/focus_nesting.dart' show isTile;
import '../../components/remote/focus_targets.dart';
import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import 'list_rail.dart';

/// The rail of lists beside the chosen one's [section], as a TV remote sees
/// them. Right from the rail goes to where the list was left, or its first
/// title; Left from the list's edge goes to the list chosen, and from there to
/// the app's navigation. None needs anything level across the gap, and Up and
/// Down stay on their side. Other inputs are untouched.
class ListPanes extends StatefulWidget {
  const ListPanes({
    super.key,
    required this.railWidth,
    required this.railTop,
    required this.gap,
    required this.section,
  });

  final double railWidth;

  /// Above the rail, which scrolls through it.
  final double railTop;
  final double gap;
  final Widget section;

  /// Focuses the list's titles once the frame settles, for a control in it
  /// that goes away as it is used.
  static void toTitles(BuildContext context) {
    if (context.input != InputMode.remote) return;
    final panes = context.findAncestorStateOfType<_ListPanesState>();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (panes?.mounted ?? false) panes!._enterTitles();
      })
      ..scheduleFrame();
  }

  @override
  State<ListPanes> createState() => _ListPanesState();
}

class _ListPanesState extends State<ListPanes> {
  /// Enters at the chosen list.
  final _railGroup = GlobalKey<FocusGroupState>();
  final _sectionGroup = GlobalKey<FocusGroupState>();
  final _rail = FocusNode(
    debugLabel: 'Lists',
    canRequestFocus: false,
    skipTraversal: true,
  );
  final _section = FocusNode(
    debugLabel: 'List',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void dispose() {
    _rail.dispose();
    _section.dispose();
    super.dispose();
  }

  Iterable<FocusNode> _controlsOf(FocusNode pane) =>
      pane.traversalDescendants.where(isFocusTarget);

  bool _enterTitles() {
    final view = layoutRect(_section.context!);
    final all = _controlsOf(_section).toList();
    final shown = all.where((n) => focusRect(n).top >= view.top - 1);
    final first =
        firstInReading(shown.where(isTile)) ??
        firstInReading(shown) ??
        firstInReading(all);
    first?.requestFocus();
    return first != null;
  }

  KeyEventResult _fromRail(KeyEvent event) {
    final direction = _directionOf(event);
    if (direction == TraversalDirection.right) {
      if (!(_sectionGroup.currentState?.enter() ?? false)) _enterTitles();
      return KeyEventResult.handled;
    }
    // On to the app's navigation.
    if (direction == TraversalDirection.left) return KeyEventResult.ignored;
    return _stopAtEnd(_rail, direction);
  }

  KeyEventResult _fromSection(KeyEvent event) {
    final direction = _directionOf(event);
    if (direction != TraversalDirection.left) {
      return _stopAtEnd(_section, direction);
    }
    return _leads(_section, direction!) ||
            !(_railGroup.currentState?.enter() ?? false)
        ? KeyEventResult.ignored
        : KeyEventResult.handled;
  }

  /// Up and Down never cross to the other pane.
  KeyEventResult _stopAtEnd(FocusNode pane, TraversalDirection? direction) =>
      direction == null ||
          direction == TraversalDirection.right ||
          _leads(pane, direction)
      ? KeyEventResult.ignored
      : KeyEventResult.handled;

  /// Whether [direction] goes to something else in [pane].
  bool _leads(FocusNode pane, TraversalDirection direction) {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return true;
    // On to what is on a card, e.g. its links.
    if (direction == TraversalDirection.down &&
        focused.traversalDescendants.any(isFocusTarget)) {
      return true;
    }
    final next = nextInDirection(
      focusRect(focused),
      _controlsOf(pane).where((n) => n != focused),
      direction,
      levelOnly: direction == TraversalDirection.left,
    );
    return next != null || _unbuilt(focused, direction);
  }

  /// Whether [node]'s row or grid goes on that way, perhaps with tiles that
  /// are not built.
  bool _unbuilt(FocusNode node, TraversalDirection direction) {
    final group = FocusGroupState.maybeOf(node.context!);
    final at = group?.itemOf(node)?.widget.index;
    if (group == null || at == null || !group.keepsSideways) return false;
    final columns = group.columns;
    if (group.axis == Axis.horizontal) {
      return direction == TraversalDirection.left && at > 0;
    }
    return switch (direction) {
      TraversalDirection.left => at % columns > 0,
      TraversalDirection.up => at >= columns,
      TraversalDirection.down => at ~/ columns < (group.count - 1) ~/ columns,
      TraversalDirection.right => true,
    };
  }

  TraversalDirection? _directionOf(KeyEvent event) =>
      context.input != InputMode.remote || event is KeyUpEvent
      ? null
      : switch (event.logicalKey) {
          LogicalKeyboardKey.arrowUp => TraversalDirection.up,
          LogicalKeyboardKey.arrowDown => TraversalDirection.down,
          LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
          LogicalKeyboardKey.arrowRight => TraversalDirection.right,
          _ => null,
        };

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: widget.railWidth,
        // Short windows cannot fit every section.
        child: Focus(
          focusNode: _rail,
          includeSemantics: false,
          onKeyEvent: (_, event) => _fromRail(event),
          child: FocusScroll(
            child: Padding(
              padding: EdgeInsets.only(top: widget.railTop),
              child: ListRail(group: _railGroup),
            ),
          ),
        ),
      ),
      SizedBox(width: widget.gap),
      Expanded(
        child: Focus(
          focusNode: _section,
          includeSemantics: false,
          onKeyEvent: (_, event) => _fromSection(event),
          child: FocusGroup(key: _sectionGroup, child: widget.section),
        ),
      ),
    ],
  );
}
