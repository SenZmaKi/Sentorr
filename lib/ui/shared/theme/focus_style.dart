import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/adaptive.dart';
import 'tokens.dart';

/// How a focused control looks, resolved from the input mode: a ring, and
/// for a TV remote a heavier one with a slight lift, to be found from across
/// a room.
@immutable
class SentorrFocusStyle {
  const SentorrFocusStyle._({
    required this.ring,
    this.scale = 1,
    this.maxGrowth = 0,
  });

  static const near = SentorrFocusStyle._(ring: Borders.focus);
  static const tenFoot = SentorrFocusStyle._(
    ring: Borders.focusTenFoot,
    scale: 1.05,
    maxGrowth: 6,
  );

  static SentorrFocusStyle of(InputMode input) =>
      input == InputMode.remote ? tenFoot : near;

  /// Width of the ring, drawn [gap] outside the control.
  final double ring;
  double get gap => Borders.focus;

  /// How much a focused control grows, painted only: layout never moves.
  final double scale;

  /// The most any side grows, so a wide row stays within its margins.
  final double maxGrowth;

  bool get lifts => scale > 1;

  /// How far past its bounds a focused control draws; lists leave as much
  /// room before they clip.
  double get reach => gap + ring + maxGrowth;

  /// Between the rows of a sidebar, so the ring of one stays off the next.
  double get rowGap => lifts ? Space.s8 : Space.s4;

  /// The scale for a control of [size], wholly focused at [t] = 1.
  double scaleFor(Size size, double t) {
    final longest = size.longestSide;
    if (longest <= 0) return 1;
    final growth = math.min(longest * (scale - 1) / 2, maxGrowth) * t;
    return 1 + growth * 2 / longest;
  }
}

extension FocusStyleContext on BuildContext {
  SentorrFocusStyle get focusStyle => SentorrFocusStyle.of(input);
}
