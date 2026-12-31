import 'package:flutter/widgets.dart';

import 'adaptive.dart';

/// Sizing for a television watched from across a room, keyed on
/// [InputMode.remote]. A 1080p set lays out at about 960×540, a tablet's
/// size read from much further away.
abstract final class TenFoot {
  /// Everything set in type grows by this; headings start smaller
  /// ([SentorrType.tenFoot]) and end about where they were.
  static const double textScale = 1.15;

  /// Share of each edge a television may cut off.
  static const double overscan = 0.05;

  /// Share of the window's height for a hero, so the row beneath shows.
  static const double hero = 0.6;
}

extension TenFootContext on BuildContext {
  /// Room to keep text and controls clear of the window's edges; zero but
  /// on a television. Backgrounds and artwork may run through it. Pages in
  /// the app shell are already clear of it, with their usual gutters.
  EdgeInsets get overscan {
    if (input != InputMode.remote) return EdgeInsets.zero;
    final size = MediaQuery.sizeOf(this);
    return EdgeInsets.symmetric(
      horizontal: size.width * TenFoot.overscan,
      vertical: size.height * TenFoot.overscan,
    );
  }

  /// [inset] on every side, or the [overscan] where that is more.
  EdgeInsets clearOfEdges(double inset) {
    final o = overscan;
    return EdgeInsets.symmetric(
      horizontal: o.left > inset ? o.left : inset,
      vertical: o.top > inset ? o.top : inset,
    );
  }
}

/// The viewer's own text size, taken further for the distance. A scaler
/// rather than larger styles, so rows measured from it grow to match.
@immutable
class TenFootTextScaler extends TextScaler {
  const TenFootTextScaler(this.base);

  final TextScaler base;

  @override
  double scale(double fontSize) => base.scale(fontSize) * TenFoot.textScale;

  @override
  // Deprecated, but abstract in TextScaler.
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * TenFoot.textScale;

  @override
  bool operator ==(Object other) =>
      other is TenFootTextScaler && other.base == base;

  @override
  int get hashCode => Object.hash(TenFootTextScaler, base);
}
