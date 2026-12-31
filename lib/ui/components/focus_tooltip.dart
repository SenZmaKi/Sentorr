import 'package:flutter/material.dart';

/// A remote has no pointer to rest on a glyph and learn its name, so the
/// tooltip shows while the control is focused.
class FocusTooltip extends StatefulWidget {
  const FocusTooltip({
    super.key,
    required this.message,
    this.offset,
    required this.child,
  });

  final String message;

  /// From the middle of [child]; null keeps the theme's.
  final double? offset;
  final Widget child;

  @override
  State<FocusTooltip> createState() => _FocusTooltipState();
}

class _FocusTooltipState extends State<FocusTooltip> {
  final _tooltip = GlobalKey<TooltipState>();

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) {
      Tooltip.dismissAllToolTips();
      if (!focused) return;
      // After the control focused before has let go of its own.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Focus.of(_tooltip.currentContext!).hasFocus) {
          _tooltip.currentState?.ensureTooltipVisible();
        }
      });
    },
    child: Tooltip(
      key: _tooltip,
      message: widget.message,
      triggerMode: TooltipTriggerMode.manual,
      preferBelow: false,
      verticalOffset: widget.offset,
      child: widget.child,
    ),
  );
}
