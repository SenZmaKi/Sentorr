import 'package:flutter/widgets.dart';

/// Primitive scales from DESIGN.md "Geometry and rhythm".
abstract final class Space {
  static const double s2 = 2; // Optical micro-adjustments only.
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;
  static const double s64 = 64;

  // Exceptional feature openings only, e.g. a hero; never routine lists.
  static const double s96 = 96;
}

abstract final class Radii {
  static const double chip = 6;
  static const double control = 8;
  static const double card = 12;
  static const double panel = 16;
  static const double full = 999;
}

abstract final class Borders {
  static const double edge = 1;
  static const double focus = 2;

  /// The focus ring on a television.
  static const double focusTenFoot = 3;
}

abstract final class IconSizes {
  static const double metadata = 16;
  static const double control = 20;
  static const double navigation = 24;
}

abstract final class ControlHeights {
  static const double compact = 36;
  static const double standard = 40;
  static const double touch = 48;
}

abstract final class Motion {
  static const Duration artworkPulse = Duration(milliseconds: 1400);
  static const Duration press = Duration(milliseconds: 100);
  static const Duration hover = Duration(milliseconds: 150);
  static const Duration panel = Duration(milliseconds: 200);

  /// Focus arriving with a TV remote: the lift, and scrolling to it.
  static const Duration focus = Duration(milliseconds: 180);

  /// Two brief outline pulses locating a linked episode.
  static const Duration linkHighlight = Duration(milliseconds: 1800);

  /// Content entering view: tiles, rows and spotlight copy.
  static const Duration reveal = Duration(milliseconds: 360);

  /// Media-only: artwork zoom inside a fixed tile frame.
  static const Duration artwork = Duration(milliseconds: 450);

  /// Media-only: crossfade between spotlight titles.
  static const Duration spotlightFade = Duration(milliseconds: 700);

  /// Media-only: how long each spotlight title holds before advancing.
  static const Duration spotlightHold = Duration(seconds: 9);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve change = Curves.easeInOutCubic;
}

/// Player-specific dimensions shared by its controls.
abstract final class PlayerMetrics {
  /// Circular player targets.
  static const double control = 48;
  static const double icon = 24;

  /// Phone-sized players: lighter glyphs in the same touch targets.
  static const double iconHandheld = 18;

  /// Play in the deck, the one control found without looking.
  static const double play = 64;
  static const double iconPlay = 32;

  /// The same as a finger sees them: lighter, for more of the picture between
  /// them. What can be pressed keeps the height of [control].
  static const double controlTouch = 42;
  static const double playTouch = 56;
  static const double iconPlayTouch = 28;

  /// Seek track at rest, and while hovered or dragged.
  static const double track = 4;
  static const double trackActive = 6;
  static const double thumb = 14;
  static const double previewWidth = 240;
  static const double previewAspectRatio = 16 / 9;

  /// Floating panels over video: settings menu and queue.
  static const double menuWidth = 320;
  static const double queueWidth = 460;

  /// Wider than the queue: torrent names and their facts need the room.
  static const double torrentsWidth = 560;

  /// Idle time before controls hide during playback.
  static const Duration idle = Duration(seconds: 3);

  /// The same while keyboard or remote focus is on a control: there is no
  /// pointer to rest on it while reading its label.
  static const Duration idleFocused = Duration(seconds: 12);
}

abstract final class FontFamilies {
  static const String mono = 'GeistMono';
}

/// Raw shadow layer `(offsetX, offsetY, blur, spread, black opacity)`.
BoxShadow shadowLayer(
  double x,
  double y,
  double blur,
  double spread,
  double opacity,
) => BoxShadow(
  color: Color.fromRGBO(0, 0, 0, opacity),
  offset: Offset(x, y),
  blurRadius: blur,
  spreadRadius: spread,
);
