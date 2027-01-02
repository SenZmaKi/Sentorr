import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'adaptive.dart';

/// Another device a desktop debug build stands in for: its window takes that
/// size and the app is laid out for that input. The mouse is the finger, and
/// the arrow keys, Enter and Escape the remote. Chosen with
/// `tool/run.sh --dart-define=PREVIEW=tv`.
enum DevicePreview {
  phone(Size(844, 390), InputMode.touch),
  phoneUpright(Size(390, 844), InputMode.touch),
  tablet(Size(1180, 820), InputMode.touch),
  tv(Size(960, 540), InputMode.remote);

  const DevicePreview(this.size, this.input);

  final Size size;
  final InputMode input;

  static const _name = String.fromEnvironment('PREVIEW');

  /// Null in release builds and unless asked for.
  static final DevicePreview? current = kReleaseMode
      ? null
      : values.asNameMap()[_name];
}
