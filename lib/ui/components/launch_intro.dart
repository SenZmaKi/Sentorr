import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../shared/intro_sound.dart';
import '../shared/theme/theme.dart';

/// The mark as Android's launch screen shows it, ready to draw.
class LaunchIntroArt {
  const LaunchIntroArt(this.mark, this.background);

  final ui.Image mark;

  /// The launch screen's (android/app/src/main/res/values/colors.xml).
  final Color background;

  static Future<LaunchIntroArt> load(Brightness brightness) async {
    final dark = brightness == Brightness.dark;
    final data = await rootBundle.load(
      'assets/images/intro/mark-${dark ? 'dark' : 'light'}.webp',
    );
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return LaunchIntroArt(
      frame.image,
      dark ? const Color(0xFF111111) : const Color(0xFFF2F2F2),
    );
  }
}

/// Opens the app on Android, over whatever is still loading: the mark
/// Android's launch screen left pulses twice to a sound, then the view goes
/// through the play shape in it, into the app. Waits on the mark for as long
/// as the app is not [ready]. Any key or
/// touch skips it, and does nothing else.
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
    unawaited(_play());
  }

  Future<void> _play() async {
    // Together with the sound, unless that is slow to come.
    await IntroSound.play().timeout(
      const Duration(milliseconds: 300),
      onTimeout: () {},
    );
    if (mounted && !_skipped) unawaited(_beats.forward());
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
    unawaited(IntroSound.stop());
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

  /// Android's launch icon, in logical pixels; the shapes below are in it.
  static const _icon = 288.0;

  /// The middle of the play shape, which the view goes through.
  static const _middle = Offset(141.7, 142.8);

  /// The play shape: its edges run on to these corners, rounded off.
  static const _corners = [
    Offset(125.3, 115.0),
    Offset(175.6, 142.8),
    Offset(125.3, 170.7),
  ];
  static const _rounding = 5.0;

  /// When each pulse peaks, over [LaunchIntro.beats], and how far it goes.
  /// The sound's second beat is 240 ms in (tool/generate_intro_sound.py).
  static const _pulses = [(0.05, 0.04), (0.36, 0.09)];

  static final _play = _rounded();

  static Path _rounded() {
    final path = Path();
    for (var i = 0; i < _corners.length; i++) {
      final at = _corners[i];
      final before = _corners[(i + _corners.length - 1) % _corners.length];
      final after = _corners[(i + 1) % _corners.length];
      final from = at + (before - at) / (before - at).distance * _rounding;
      final to = at + (after - at) / (after - at).distance * _rounding;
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
