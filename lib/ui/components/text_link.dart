import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'inline_link.dart';

/// An [InlineLink] of plain words; a finger gets a taller target.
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
  Widget build(BuildContext context) => InlineLink(
    semanticLabel: semanticLabel ?? text,
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.symmetric(
        vertical: context.input.isTouch ? Space.s8 : 0,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    ),
  );
}
