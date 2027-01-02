import 'package:flutter/material.dart';

/// The player's own colour scheme. Filling the window it is always [dark], white
/// controls on a scrim over the picture ([ImageOverlayContext]); [light] is for
/// the docked card, which sits among a light app's pages. Captions always use
/// [OverlayColors] because they are read against the picture.
@immutable
class PlayerColors extends ThemeExtension<PlayerColors> {
  const PlayerColors({
    required this.foreground,
    required this.foregroundSecondary,
    required this.foregroundMuted,
    required this.onForeground,
    required this.controlSurface,
    required this.controlGroup,
    required this.scrim,
    required this.focus,
    required this.inactiveTrack,
    required this.stateHover,
    required this.statePressed,
    required this.trackUnloaded,
    required this.trackHover,
    required this.artworkFade,
  });

  /// Glyphs, titles and the played track.
  final Color foreground;
  final Color foregroundSecondary;
  final Color foregroundMuted;

  /// Content on a [foreground] fill, e.g. the speed badge.
  final Color onForeground;

  /// Small surfaces drawn straight on the picture: feedback discs, the
  /// scrub time bubble.
  final Color controlSurface;

  /// What related controls share over the picture: a pill a little lighter
  /// than the fade beneath it.
  final Color controlGroup;

  /// Contrasting outline around seek thumbnails over arbitrary video frames.
  Color get previewBorder => foreground.withValues(alpha: 0.8);

  /// Video remains on a dark backing while its image decodes, even in light
  /// mode. Border and timestamp continue to follow the selected theme.
  Color get previewBackdrop => const Color(0xFF000000);

  /// Veils over the whole picture: end screen, errors, the docked player's
  /// hover state, the opening cover.
  final Color scrim;
  final Color focus;

  /// The downloaded spans of the seek track; also disabled glyphs.
  final Color inactiveTrack;
  final Color stateHover;
  final Color statePressed;
  final Color trackUnloaded;
  final Color trackHover;

  /// Fade behind what is drawn straight on the picture (dark mode).
  final List<Color> artworkFade;

  static const dark = PlayerColors(
    foreground: Color(0xFFFFFFFF),
    foregroundSecondary: Color(0xFFD4D4D4),
    foregroundMuted: Color(0xFFA3A3A3),
    onForeground: Color(0xFF000000),
    controlSurface: Color(0xCC000000), // black 80%
    controlGroup: Color(0x29FFFFFF), // white 16%
    scrim: Color(0x99000000), // black 60%
    focus: Color(0xFFFFFFFF),
    inactiveTrack: Color(0xFF888888),
    stateHover: Color(0x26FFFFFF), // white 15%
    statePressed: Color(0x40FFFFFF), // white 25%
    trackUnloaded: Color(0x4DFFFFFF), // white 30%
    trackHover: Color(0x99FFFFFF), // white 60%
    artworkFade: [Color(0x00000000), Color(0xCC000000)],
  );

  static const light = PlayerColors(
    foreground: Color(0xFF171717),
    foregroundSecondary: Color(0xFF4D4D4D),
    foregroundMuted: Color(0xFF606060),
    onForeground: Color(0xFFFFFFFF),
    controlSurface: Color(0xF2FFFFFF), // white 95%
    controlGroup: Color(0x14000000), // black 8%
    scrim: Color(0xD9F3F3F3), // surface 85%: the picture stays faintly seen
    focus: Color(0xFF171717),
    inactiveTrack: Color(0xFF8A8A8A),
    stateHover: Color(0x14000000), // black 8%
    statePressed: Color(0x24000000), // black 14%
    trackUnloaded: Color(0x26000000), // black 15%
    trackHover: Color(0x66000000), // black 40%
    artworkFade: [Color(0x00F3F3F3), Color(0x00F3F3F3)],
  );

  @override
  PlayerColors copyWith() => this;

  @override
  PlayerColors lerp(PlayerColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PlayerColors(
      foreground: l(foreground, other.foreground),
      foregroundSecondary: l(foregroundSecondary, other.foregroundSecondary),
      foregroundMuted: l(foregroundMuted, other.foregroundMuted),
      onForeground: l(onForeground, other.onForeground),
      controlSurface: l(controlSurface, other.controlSurface),
      controlGroup: l(controlGroup, other.controlGroup),
      scrim: l(scrim, other.scrim),
      focus: l(focus, other.focus),
      inactiveTrack: l(inactiveTrack, other.inactiveTrack),
      stateHover: l(stateHover, other.stateHover),
      statePressed: l(statePressed, other.statePressed),
      trackUnloaded: l(trackUnloaded, other.trackUnloaded),
      trackHover: l(trackHover, other.trackHover),
      artworkFade: [
        for (var i = 0; i < artworkFade.length; i++)
          l(artworkFade[i], other.artworkFade[i]),
      ],
    );
  }
}
