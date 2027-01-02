import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// The mark as Android's launch screen shows it, ready to draw.
class LaunchIntroArt {
  const LaunchIntroArt(this.mark, this.brightness, this._side, this._offset);

  /// Android's launch icon, in logical pixels.
  static const icon = 288.0;

  /// The mark, cut out of its background.
  final ui.Image mark;
  final Brightness brightness;

  /// The square of icon artwork [mark] shows, and where the artwork starts in
  /// it. Nightly's differs, making room for its badge (tool/generate_icons.py).
  final double _side;
  final Offset _offset;

  double get scale => icon / _side;

  /// A point of the 1024 px icon artwork, in the launch icon.
  Offset place(Offset artwork) => (artwork + _offset) * scale;

  /// The launch screen's (android/app/src/main/res/values/colors.xml).
  Color get background => brightness == Brightness.dark
      ? const Color(0xFF111111)
      : const Color(0xFFF2F2F2);

  static String _path(Brightness brightness) =>
      'assets/images/intro/mark-${brightness.name}';

  static Future<ui.Image> _image(Brightness brightness) async {
    final data = await rootBundle.load('${_path(brightness)}.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  static Future<LaunchIntroArt> load(Brightness brightness) async {
    final placing = jsonDecode(
      await rootBundle.loadString('${_path(brightness)}.json', cache: false),
    ) as Map<String, dynamic>;
    return LaunchIntroArt(
      await _image(brightness),
      brightness,
      (placing['side'] as num).toDouble(),
      Offset(
        (placing['x'] as num).toDouble(),
        (placing['y'] as num).toDouble(),
      ),
    );
  }
}

/// The app as the intro shows it: in focus, and out of it.
class LaunchIntroPicture {
  LaunchIntroPicture._(this.sharp, this.soft);

  final ui.Image sharp, soft;

  /// Call between frames, once [app] has painted.
  static LaunchIntroPicture take(RenderRepaintBoundary app, double pixelRatio) {
    final sharp = app.toImageSync(pixelRatio: pixelRatio);
    // Blurred once, small, rather than on every frame at full size.
    final size = app.size / 4;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      sharp,
      Offset.zero & Size(sharp.width.toDouble(), sharp.height.toDouble()),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 4,
          sigmaY: 4,
          tileMode: TileMode.clamp,
        ),
    );
    final blurred = recorder.endRecording();
    final soft = blurred.toImageSync(size.width.ceil(), size.height.ceil());
    blurred.dispose();
    return LaunchIntroPicture._(sharp, soft);
  }

  void dispose() {
    sharp.dispose();
    soft.dispose();
  }
}
