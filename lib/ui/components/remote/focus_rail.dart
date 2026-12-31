import 'package:flutter/widgets.dart';

import 'focus_group.dart';
import 'focus_targets.dart';
import 'remote_controller.dart';

/// The navigation rail beside a route's pages. Left from the edge of a page
/// comes here, to the entry of the [FocusGroup] inside; Right goes back to
/// what the page last had.
class FocusRail extends StatefulWidget {
  const FocusRail({super.key, required this.child});

  final Widget child;

  /// Call as a destination is chosen: focus then goes on to its page, once
  /// that has somewhere for it, unless the viewer moves first.
  static void chosen(BuildContext context) =>
      RemoteController.maybeOf(context)?.handOver();

  @override
  State<FocusRail> createState() => FocusRailState();
}

class FocusRailState extends State<FocusRail> {
  RemoteController? _remote;
  final _node = FocusNode(
    debugLabel: 'Rail',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = RemoteController.maybeOf(context);
    if (remote == _remote) return;
    _remote?.rails.remove(this);
    _remote = remote?..rails.add(this);
  }

  @override
  void dispose() {
    _remote?.rails.remove(this);
    _node.dispose();
    super.dispose();
  }

  FocusScopeNode? get route => routeScopeOf(_node);
  bool holds(FocusNode node) => node.ancestors.contains(_node);
  List<FocusNode> get targets =>
      _node.traversalDescendants.where(isFocusTarget).toList();

  bool enter() {
    final first = firstInReading(targets);
    if (first == null) return false;
    for (final group in groupsAround(first)) {
      if (group.enter()) return true;
    }
    first.requestFocus();
    return true;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, includeSemantics: false, child: widget.child);
}
