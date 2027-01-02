import 'package:flutter/material.dart';

import '../layout/adaptive.dart';
import 'colors.dart';
import 'brand.dart';
import 'depth.dart';
import 'player_colors.dart';
import 'typography.dart';
import 'tokens.dart';

export 'captions.dart';
export 'colors.dart';
export 'brand.dart';
export 'density.dart';
export 'depth.dart';
export 'focus_style.dart';
export 'player_colors.dart';
export 'tokens.dart';
export 'typography.dart';

/// The app's theme. [input] is what the app is mostly used with: a TV
/// remote implies a television, whose type is set for the distance.
ThemeData buildSentorrTheme(
  Brightness brightness, {
  InputMode input = InputMode.pointer,
}) {
  final c = brightness == Brightness.dark
      ? SentorrColors.dark
      : SentorrColors.light;
  final type = SentorrType.of(input);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.action,
    onPrimary: c.onAction,
    secondary: c.surfaceControl,
    onSecondary: c.foreground,
    surface: c.surface,
    onSurface: c.foreground,
    onSurfaceVariant: c.foregroundSecondary,
    error: c.error,
    onError: c.onAction,
    outline: c.borderControl,
    outlineVariant: c.borderSubtle,
    // Automatic Material surface tint is disabled per the depth contract.
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: SentorrType.face.text,
    scaffoldBackgroundColor: c.canvas,
    textTheme: type.toTextTheme(c.foreground),
    splashFactory: NoSplash.splashFactory,
    hoverColor: c.stateHover,
    highlightColor: c.statePressed,
    focusColor: Colors.transparent,
    dividerTheme: DividerThemeData(
      color: c.borderSubtle,
      thickness: 1,
      space: 1,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(Radii.control),
        border: Border.all(color: c.borderStrong),
      ),
      textStyle: type.caption.copyWith(color: c.foreground),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: c.action,
      inactiveTrackColor: c.surfaceInset,
      thumbColor: c.action,
      overlayColor: c.stateHover.withValues(alpha: 0.5),
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 7,
        elevation: 1,
      ),
    ),
    extensions: [
      brightness == Brightness.dark ? SentorrBrand.dark : SentorrBrand.light,
      c,
      SentorrDepth.resolve(c, brightness),
      type,
      brightness == Brightness.dark ? PlayerColors.dark : PlayerColors.light,
    ],
  );
}

extension SentorrThemeContext on BuildContext {
  SentorrBrand get brand => Theme.of(this).extension<SentorrBrand>()!;
  SentorrColors get colors => Theme.of(this).extension<SentorrColors>()!;
  SentorrDepth get depth => Theme.of(this).extension<SentorrDepth>()!;
  SentorrType get type => Theme.of(this).extension<SentorrType>()!;
  PlayerColors get player => Theme.of(this).extension<PlayerColors>()!;
}

/// Explicit presentation context for controls placed over artwork or video:
/// resolves the dark roles regardless of app brightness, so feature widgets
/// never branch on brightness themselves.
class ImageOverlayContext extends StatelessWidget {
  const ImageOverlayContext({super.key, required this.child});

  final Widget child;

  static final _near = buildSentorrTheme(Brightness.dark);
  static final _tenFoot = buildSentorrTheme(
    Brightness.dark,
    input: InputMode.remote,
  );

  static ThemeData themeOf(BuildContext context) =>
      context.input == InputMode.remote ? _tenFoot : _near;

  @override
  Widget build(BuildContext context) =>
      Theme(data: themeOf(context), child: child);
}
