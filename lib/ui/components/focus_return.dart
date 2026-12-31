import 'package:flutter/widgets.dart';

import '../shared/layout/adaptive.dart';
import 'remote/remote.dart';

/// Gives focus back to what had it in [child] once the layer that [covered]
/// it is gone, so arrows carry on from the tile that was opened. Not on
/// touch, where focus would only raise a keyboard. A TV remote has
/// [PageFocus] do it, which also knows where to go when that is gone.
class FocusReturn extends StatefulWidget {
  const FocusReturn({super.key, required this.covered, required this.child});

  final bool covered;
  final Widget child;

  @override
  State<FocusReturn> createState() => _FocusReturnState();
}

class _FocusReturnState extends State<FocusReturn> {
  FocusNode? _left;

  @override
  void didUpdateWidget(FocusReturn old) {
    super.didUpdateWidget(old);
    if (old.covered == widget.covered) return;
    if (widget.covered) {
      final focused = FocusManager.instance.primaryFocus;
      _left = focused is! FocusScopeNode && _holds(focused) ? focused : null;
      return;
    }
    final left = _left;
    _left = null;
    if (left == null || context.input != InputMode.pointer) return;
    // Once the page takes focus again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.covered) return;
      if (_holds(left) && left.canRequestFocus) left.requestFocus();
    });
  }

  bool _holds(FocusNode? node) {
    final inside = node?.context;
    if (inside == null || !inside.mounted) return false;
    return inside.findAncestorStateOfType<_FocusReturnState>() == this;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
