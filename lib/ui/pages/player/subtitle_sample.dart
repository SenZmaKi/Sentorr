import 'package:flutter/material.dart';

import '../../../settings/subtitle_style.dart';
import '../../shared/theme/theme.dart';
import 'caption_text.dart';

/// A caption over a stand-in for the picture, since settings may cover the
/// real one, and nobody may be speaking.
class SubtitleSample extends StatelessWidget {
  const SubtitleSample(this.style, {super.key});

  final SubtitleStyle style;

  static const _size = 14.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: Space.s64,
      padding: const EdgeInsets.symmetric(horizontal: Space.s8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: OverlayColors.inactiveTrack,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      // Large text on a narrow panel still shows whole.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: CaptionText(
          'Subtitle sample',
          size: _size * style.scale / 100,
          background: style.background,
        ),
      ),
    ),
  );
}
