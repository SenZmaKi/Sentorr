import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../shared/theme/theme.dart';

/// The mark as Android's launch screen shows it, ready to draw.
class LaunchIntroArt {
  const LaunchIntroArt(this.mark, this.background, this._side, this._offset);

  /// Android's launch icon, in logical pixels.
  static const icon = 288.0;

  final ui.Image mark;

  /// The square of icon artwork [mark] shows, and where the artwork starts in
  /// it. Nightly's differs, making room for its badge (tool/generate_icons.py).
  final double _side;
  final Offset _offset;

  double get scale => icon / _side;

  /// A point of the 1024 px icon artwork, in the launch icon.
  Offset place(Offset artwork) => (artwork + _offset) * scale;

  /// The launch screen's (android/app/src/main/res/values/colors.xml).
  final Color background;

  static Future<LaunchIntroArt> load(Brightness brightness) async {
    final dark = brightness == Brightness.dark;
    final path = 'assets/images/intro/mark-${dark ? 'dark' : 'light'}';
    final placing = jsonDecode(
      await rootBundle.loadString('$path.json', cache: false),
    ) as Map<String, dynamic>;
    final data = await rootBundle.load('$path.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return LaunchIntroArt(
      frame.image,
      dark ? const Color(0xFF111111) : const Color(0xFFF2F2F2),
      (placing['side'] as num).toDouble(),
      Offset(
        (placing['x'] as num).toDouble(),
        (placing['y'] as num).toDouble(),
      ),
    );
  }
}

/// Opens the app on Android, over whatever is still loading: the mark
/// Android's launch screen left pulses twice, then the view goes through
/// the play shape in it, into the app. Waits on the mark for as long as the
/// app is not [ready]. Any key or touch skips it, and does nothing else.
class LaunchIntro extends StatefulWidget {
  const LaunchIntro({
    super.key,
    required this.art,
    required this.ready,
    required this.onDone,
  });

  final LaunchIntroArt art;

  /// The app is there to be shown.
  final bool ready;
  final VoidCallback onDone;

  static const beats = Duration(milliseconds: 800);
  static const through = Duration(milliseconds: 500);

  @override
  State<LaunchIntro> createState() => _LaunchIntroState();
}

class _LaunchIntroState extends State<LaunchIntro>
    with TickerProviderStateMixin {
  late final _beats = AnimationController(
    vsync: this,
    duration: LaunchIntro.beats,
  )..addStatusListener((_) => _leaveWhenReady());
  late final _through = AnimationController(
    vsync: this,
    duration: LaunchIntro.through,
  )..addStatusListener(_left);
  bool _skipped = false, _leaving = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    unawaited(_beats.forward());
  }

  @override
  void didUpdateWidget(LaunchIntro old) {
    super.didUpdateWidget(old);
    if (widget.ready && !old.ready) _leaveWhenReady();
  }

  /// Volume is still the system's.
  static final _passes = {
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeDown,
    LogicalKeyboardKey.audioVolumeMute,
  };

  KeyEventResult _key(KeyEvent event) {
    if (_passes.contains(event.logicalKey)) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _skip();
    return KeyEventResult.handled;
  }

  void _skip() {
    if (_skipped) return;
    _skipped = true;
    _beats.stop();
    _through.duration = Motion.hover;
    if (_through.isAnimating) _through.forward();
    _leaveWhenReady();
  }

  void _leaveWhenReady() {
    if (_leaving || !widget.ready || !(_skipped || _beats.isCompleted)) return;
    _leaving = true;
    // The app's first frames are its slowest; the way in starts after them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted) unawaited(_through.forward());
        })
        ..scheduleFrame();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _left(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onDone();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    _beats.dispose();
    _through.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _skip(),
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _IntroPainter(widget.art, _beats, _through),
        ),
      ),
    ),
  );
}

class _IntroPainter extends CustomPainter {
  _IntroPainter(this.art, this.beats, this.through)
    : super(repaint: Listenable.merge([beats, through]));

  final LaunchIntroArt art;
  final Animation<double> beats, through;

  static const _icon = LaunchIntroArt.icon;

  /// The middle of the play shape, which the view goes through. This and the
  /// shape are in the icon artwork's pixels.
  static const _center = Offset(503.7, 502.6);

  /// The play shape: its edges run on to these corners, rounded off.
  static const _corners = [
    Offset(430.6, 378.7),
    Offset(654.9, 502.6),
    Offset(430.6, 627.0),
  ];
  static const _rounding = 22.3;

  /// When each pulse peaks, over [LaunchIntro.beats], and how far it goes.
  static const _pulses = [(0.05, 0.04), (0.36, 0.09)];

  late final _middle = art.place(_center);
  late final _play = _rounded();

  Path _rounded() {
    final corners = _corners.map(art.place).toList();
    final rounding = _rounding * art.scale;
    final path = Path();
    for (var i = 0; i < corners.length; i++) {
      final at = corners[i];
      final before = corners[(i + corners.length - 1) % corners.length];
      final after = corners[(i + 1) % corners.length];
      final from = at + (before - at) / (before - at).distance * rounding;
      final to = at + (after - at) / (after - at).distance * rounding;
      i == 0 ? path.moveTo(from.dx, from.dy) : path.lineTo(from.dx, from.dy);
      path.quadraticBezierTo(at.dx, at.dy, to.dx, to.dy);
    }
    return path..close();
  }

  double get _pulse {
    var scale = 1.0;
    for (final (peak, size) in _pulses) {
      final t = beats.value - peak;
      // Up fast, then settling.
      scale += size * (t < 0 ? max(0, 1 + t / 0.05) : exp(-t * 7));
    }
    // Still before the first, and by the end.
    final edge = min(beats.value / 0.05, (1 - beats.value) / 0.2);
    return 1 + (scale - 1) * edge.clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeIn.transform(through.value);
    // Far enough in that the play shape is past every edge.
    final reach = size.bottomRight(Offset.zero).distance / 2 / 12;
    final scale = _pulse * pow(reach, t);
    final origin = size.center(Offset.zero) - const Offset(_icon, _icon) / 2;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(origin.dx + _middle.dx, origin.dy + _middle.dy)
      ..scale(scale)
      ..translate(-_middle.dx, -_middle.dy);
    final all = Rect.fromCircle(center: _middle, radius: size.longestSide);
    final background = Paint()..color = art.background;
    if (through.value > 0) {
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(all)
          ..addPath(_play, Offset.zero),
      );
    }
    canvas
      ..drawRect(all, background)
      ..drawImageRect(
        art.mark,
        Offset.zero &
            Size(art.mark.width.toDouble(), art.mark.height.toDouble()),
        const Rect.fromLTWH(0, 0, _icon, _icon),
        Paint()..filterQuality = FilterQuality.medium,
      )
      ..restore();
    if (through.value == 0) return;
    // The app comes up through the shape rather than snapping into it.
    final veil = (1 - through.value / 0.5).clamp(0.0, 1.0);
    if (veil == 0) return;
    canvas
      ..save()
      ..translate(origin.dx + _middle.dx, origin.dy + _middle.dy)
      ..scale(scale)
      ..translate(-_middle.dx, -_middle.dy)
      ..drawPath(_play, Paint()..color = art.background.withValues(alpha: veil))
      ..restore();
  }

  @override
  bool shouldRepaint(_IntroPainter old) => old.art != art;
}
