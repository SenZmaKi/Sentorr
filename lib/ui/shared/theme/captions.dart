import 'package:flutter/painting.dart';

import 'colors.dart';

/// Shadows that lift caption text off the picture, by what is behind it.
abstract final class CaptionShadows {
  static const _near = Shadow(
    blurRadius: 4,
    color: OverlayColors.controlSurface,
  );

  /// Over a box, which does most of the work.
  static const boxed = [_near];

  /// With nothing behind the text.
  static const bare = [
    _near,
    Shadow(blurRadius: 12, color: OverlayColors.controlSurface),
  ];

  /// A solid edge all round text of [fontSize], which it grows with.
  static List<Shadow> outline(double fontSize) {
    final width = (fontSize * 0.06).clamp(1.0, 5.0);
    final corner = width * 0.7;
    return [
      for (final offset in [
        Offset(width, 0),
        Offset(-width, 0),
        Offset(0, width),
        Offset(0, -width),
        Offset(corner, corner),
        Offset(-corner, corner),
        Offset(corner, -corner),
        Offset(-corner, -corner),
      ])
        Shadow(offset: offset, color: OverlayColors.onForeground),
    ];
  }
}
