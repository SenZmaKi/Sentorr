import 'package:flutter/material.dart';

import '../../../settings/subtitle_style.dart';
import '../../shared/theme/theme.dart';

/// Caption lines as they look over the picture, at [size].
class CaptionText extends StatelessWidget {
  const CaptionText(
    this.text, {
    super.key,
    required this.size,
    this.background = SubtitleBackground.box,
  });

  final String text;
  final double size;
  final SubtitleBackground background;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: text,
      style: background == SubtitleBackground.box
          ? TextStyle(background: Paint()..color = OverlayColors.scrim)
          : null,
    ),
    textAlign: TextAlign.center,
    style: context.type.body.copyWith(
      fontSize: size,
      height: 1.35,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      color: OverlayColors.foreground,
      shadows: switch (background) {
        SubtitleBackground.box => CaptionShadows.boxed,
        SubtitleBackground.outline => CaptionShadows.outline(size),
        SubtitleBackground.none => CaptionShadows.bare,
      },
    ),
  );
}
