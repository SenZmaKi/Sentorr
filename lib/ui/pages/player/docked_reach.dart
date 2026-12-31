import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/remote/focus_targets.dart';
import '../../shared/layout/adaptive.dart';

/// The way to the docked player and back with a TV remote. It sits in the
/// corner, past the end of a page, which can be a long way down; so Right
/// with nothing further right goes to it too, from anywhere. Left from it
/// returns to where the viewer was.
class DockedReach extends StatefulWidget {
  const DockedReach({
    super.key,
    required this.docked,
    required this.app,
    required this.builder,
  });

  final bool docked;
  final Widget app;

  /// Lays the two over each other: [app] is given to it wrapped, and what
  /// it wraps [card] around is the player.
  final Widget Function(Widget app, Widget Function(Widget player) card)
  builder;

  @override
  State<DockedReach> createState() => _DockedReachState();
}

class _DockedReachState extends State<DockedReach> {
  final _card = FocusNode(
    debugLabel: 'Docked player',
    canRequestFocus: false,
    skipTraversal: true,
  );
  late final _action = _ReachAction(_pastTheEnd);
  FocusNode? _from;

  /// The press under way is a new one, not a key held along a row.
  bool _fresh = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_heard);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_heard);
    _card.dispose();
    super.dispose();
  }

  bool _heard(KeyEvent event) {
    _fresh = event is KeyDownEvent;
    return false;
  }

  void _pastTheEnd(TraversalDirection direction) {
    if (!widget.docked ||
        !_fresh ||
        direction != TraversalDirection.right ||
        context.input != InputMode.remote) {
      return;
    }
    final to = firstInReading(_card.traversalDescendants.where(isFocusTarget));
    if (to == null) return;
    _from = FocusManager.instance.primaryFocus;
    to.requestFocus();
  }

  KeyEventResult _leave(FocusNode node, KeyEvent event) {
    final from = _from, focused = FocusManager.instance.primaryFocus;
    if (!widget.docked ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft ||
        from == null ||
        focused == null ||
        !isFocusTarget(from)) {
      return KeyEventResult.ignored;
    }
    final further = nextInDirection(
      focusRect(focused),
      _card.traversalDescendants.where((n) => n != focused && isFocusTarget(n)),
      TraversalDirection.left,
      levelOnly: true,
    );
    if (further != null) return KeyEventResult.ignored;
    _from = null;
    from.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    Actions(actions: {DirectionalFocusIntent: _action}, child: widget.app),
    (player) => Focus(
      focusNode: _card,
      includeSemantics: false,
      onKeyEvent: _leave,
      child: player,
    ),
  );
}

/// Moves focus as the app does, and tells of a press that led nowhere.
class _ReachAction extends DirectionalFocusAction {
  _ReachAction(this.onNowhere);

  final ValueChanged<TraversalDirection> onNowhere;

  @override
  void invoke(DirectionalFocusIntent intent) {
    final moved = primaryFocus!.focusInDirection(intent.direction);
    if (!moved) onNowhere(intent.direction);
  }
}
