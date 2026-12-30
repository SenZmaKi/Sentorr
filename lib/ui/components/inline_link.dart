import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'interactive.dart';

/// Text that opens something: underlined on hover and focus, with its own
/// target even inside a tile that does something else.
class InlineLink extends StatelessWidget {
  const InlineLink({
    super.key,
    required this.onTap,
    required this.semanticLabel,
    this.focusColor,
    required this.child,
  });

  final VoidCallback onTap;
  final String semanticLabel;

  /// Over artwork, the overlay's own focus role.
  final Color? focusColor;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: Interactive(
      button: false,
      borderRadius: Radii.chip,
      semanticLabel: semanticLabel,
      focusColor: focusColor,
      onTap: onTap,
      builder: (context, state) => DefaultTextStyle.merge(
        style: TextStyle(
          decoration: state.hovered || state.focused
              ? TextDecoration.underline
              : TextDecoration.none,
        ),
        child: child,
      ),
    ),
  );
}
