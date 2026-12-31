import 'package:flutter/material.dart';

import '../../components/interactive.dart';
import '../../components/remote/focus_group.dart';
import '../../components/remote/focus_targets.dart';
import '../../components/remote/remote.dart';

/// A list of rows as a TV remote sees it: Up and Down go row by row, Right
/// onto a row's own actions and Left back. It is entered at [entry] the
/// first time and then where it was left. Showing more rows from beneath
/// them goes on to the first new one.
class RowFocus extends StatefulWidget {
  const RowFocus({
    super.key,
    required this.ids,
    this.entry,
    required this.child,
  });

  /// The rows in order, each in a [FocusItem] of its index and id.
  final List<String> ids;

  /// The row to start on, e.g. the next episode to watch.
  final String? entry;
  final Widget child;

  @override
  State<RowFocus> createState() => RowFocusState();
}

class RowFocusState extends State<RowFocus> {
  final _group = GlobalKey<FocusGroupState>();
  bool _entered = false;

  @override
  void didUpdateWidget(RowFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.ids, now = widget.ids;
    if (before.isEmpty) return;
    if (now.isEmpty || now.first != before.first) {
      // Another season.
      _entered = false;
    } else if (now.length > before.length &&
        now[before.length - 1] == before.last &&
        _beneath) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _group.currentState?.itemAt(before.length)?.target?.requestFocus();
      });
    }
  }

  /// Focus is on what follows the rows.
  bool get _beneath {
    final node = FocusManager.instance.primaryFocus;
    final group = _group.currentState;
    return node != null &&
        group != null &&
        group.holds(node) &&
        group.itemOf(node) == null;
  }

  int? get _entry {
    final entry = widget.entry;
    if (_entered || entry == null) return null;
    final at = widget.ids.indexOf(entry);
    return at < 0 ? null : at;
  }

  bool enter() {
    final group = _group.currentState;
    return group != null && (group.enter() || group.enterFirst());
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) {
      if (focused && !_entered) setState(() => _entered = true);
    },
    child: FocusGroup.column(
      key: _group,
      itemCount: widget.ids.length,
      entry: _entry,
      child: widget.child,
    ),
  );
}

/// Takes a remote to the rows at [section], else to its first control, or
/// the selected one of its choices with [choice]. False when it has none.
bool focusSection(BuildContext section, {bool choice = false}) {
  RowFocusState? rows;
  void visit(Element element) {
    if (rows != null) return;
    if (element case StatefulElement(state: final RowFocusState state)) {
      rows = state;
    } else {
      element.visitChildren(visit);
    }
  }

  if (!choice) {
    section.visitChildElements(visit);
    if (rows?.enter() ?? false) return true;
  }
  final targets = [
    for (final n
        in scopeAround(section)?.traversalDescendants ?? const <FocusNode>[])
      if (isFocusTarget(n) && _isIn(n.context!, section)) n,
  ];
  final node =
      (choice
          ? targets.where((n) => _isSelected(n.context!)).firstOrNull
          : null) ??
      firstInReading(targets);
  node?.requestFocus();
  return node != null;
}

bool _isIn(BuildContext context, BuildContext section) {
  var found = false;
  context.visitAncestorElements((e) => !(found = e == section));
  return found;
}

bool _isSelected(BuildContext context) =>
    context.findAncestorWidgetOfExactType<Interactive>()?.selected ?? false;
