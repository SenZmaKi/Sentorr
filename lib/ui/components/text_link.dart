import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'interactive.dart';

/// Words in running text that lead somewhere, underlined under the pointer
/// or focus; a finger gets a taller target.
class TextLink extends StatelessWidget {
  const TextLink(
    this.text, {
    super.key,
    required this.onTap,
    required this.style,
    this.semanticLabel,
  });

  final String text;
  final VoidCallback onTap;
  final TextStyle style;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: Interactive(
      button: false,
      borderRadius: Radii.chip,
      semanticLabel: semanticLabel ?? text,
      onTap: onTap,
      builder: (context, state) => Padding(
        padding: EdgeInsets.symmetric(
          vertical: context.input.isTouch ? Space.s8 : 0,
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(
            decoration: state.hovered || state.focused
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      ),
    ),
  );
}
