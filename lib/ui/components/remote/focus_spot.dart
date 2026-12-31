import 'package:flutter/widgets.dart';

import '../../shared/layout/adaptive.dart';
import 'focus_group.dart';
import 'focus_targets.dart';

/// Somewhere an action sends a TV remote's focus on to, e.g. from the torrent
/// just chosen to the button that plays it. Reach it with a [GlobalKey] and
/// [FocusSpotState.focus]. Inert without a remote.
class FocusSpot extends StatefulWidget {
  const FocusSpot({super.key, this.onFocusChange, required this.child});

  /// Told as focus comes to anything in [child], and leaves it.
  final ValueChanged<bool>? onFocusChange;
  final Widget child;

  @override
  State<FocusSpot> createState() => FocusSpotState();
}

class FocusSpotState extends State<FocusSpot> {
  final _node = FocusNode(
    debugLabel: 'Focus spot',
    canRequestFocus: false,
    skipTraversal: true,
  );

  bool get focused => _node.hasFocus;

  /// Focuses the first control here, or where its group is entered at, once
  /// what the action changes is built.
  void focus() {
    if (context.input != InputMode.remote) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        final first = firstInReading(
          _node.traversalDescendants.where(isFocusTarget),
        );
        if (first == null) return;
        for (final group in groupsAround(first)) {
          if (group.context.findAncestorStateOfType<FocusSpotState>() != this) {
            break;
          }
          if (group.enter()) return;
        }
        first.requestFocus();
      })
      ..scheduleFrame();
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    includeSemantics: false,
    onFocusChange: widget.onFocusChange,
    child: widget.child,
  );
}
