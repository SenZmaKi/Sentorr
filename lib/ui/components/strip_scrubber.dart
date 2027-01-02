import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'interactive.dart';

/// A drawn strip, e.g. a career's or a history's, as one stop for a TV
/// remote: Left and Right go along it until its ends, and Select opens what
/// is picked.
class StripScrubber extends StatelessWidget {
  const StripScrubber({
    super.key,
    required this.label,
    required this.onStep,
    required this.onLeave,
    required this.onOpen,
    required this.child,
  });

  final String label;

  /// Picks the mark so many along; false when there is none.
  final bool Function(int by) onStep;
  final VoidCallback onLeave;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    // The latest is picked on arrival, so what Select does is in view.
    onFocusChange: (focused) => focused ? onStep(0) : onLeave(),
    onKeyEvent: (_, e) {
      if (e is KeyUpEvent) return KeyEventResult.ignored;
      final by = switch (e.logicalKey) {
        LogicalKeyboardKey.arrowLeft => -1,
        LogicalKeyboardKey.arrowRight => 1,
        _ => 0,
      };
      return by != 0 && onStep(by)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    },
    child: Interactive(
      semanticLabel: label,
      onTap: onOpen,
      builder: (context, _) => child,
    ),
  );
}
