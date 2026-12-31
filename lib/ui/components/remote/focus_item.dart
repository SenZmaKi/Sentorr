import 'package:flutter/widgets.dart';

import '../../shared/layout/adaptive.dart';
import 'focus_group.dart';
import 'focus_nesting.dart';
import 'focus_targets.dart';

/// One item of the enclosing [FocusGroup] row, column or grid. Give it an
/// [id] unique in the group, and focus follows the item as others are added,
/// removed or reordered. Must be a box, at the top of the list's own item.
class FocusItem extends StatefulWidget {
  const FocusItem({
    super.key,
    required this.index,
    this.id,
    required this.child,
  });

  final int index;
  final Object? id;
  final Widget child;

  @override
  State<FocusItem> createState() => FocusItemState();
}

class FocusItemState extends State<FocusItem>
    with AutomaticKeepAliveClientMixin {
  final _node = FocusNode(
    debugLabel: 'Focus item',
    canRequestFocus: false,
    skipTraversal: true,
  );
  FocusGroupState? group;
  FocusNode? _lastNode;

  static FocusItemState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<FocusItemState>();

  /// The focused tile stays built however far its list scrolls from it.
  @override
  bool get wantKeepAlive => _node.hasFocus;

  bool get focused => _node.hasFocus;
  bool get laidOut => !layoutRect(context).isEmpty;

  void note(FocusNode node) => _lastNode = node;

  /// Where focus lands in the item: the control it was last in, else the
  /// first; a tile rather than what is on it.
  FocusNode? get target {
    final nodes = outermost(_node.traversalDescendants.where(isFocusTarget));
    final last = _lastNode;
    return nodes
            .where((n) => n == last || (last?.ancestors.contains(n) ?? false))
            .firstOrNull ??
        firstInReading(nodes);
  }

  @override
  void initState() {
    super.initState();
    group = FocusGroupState.maybeOf(context);
    group?.add(this);
  }

  @override
  void activate() {
    super.activate();
    group?.remove(this, widget.index);
    group = FocusGroupState.maybeOf(context);
    group?.add(this);
  }

  @override
  void didUpdateWidget(FocusItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    group?.remove(this, old.index);
    group?.add(this);
    if (!_node.hasFocus) return;
    if (old.id != null && old.id != widget.id) {
      group?.follow(old.id!);
    } else if (old.index != widget.index) {
      group?.itemMoved(widget.index);
    }
  }

  @override
  void dispose() {
    group?.remove(this, widget.index);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (context.input != InputMode.remote) return widget.child;
    return Focus(
      focusNode: _node,
      includeSemantics: false,
      onFocusChange: (_) => updateKeepAlive(),
      child: widget.child,
    );
  }
}
