import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';

import '../shared/theme/theme.dart';
import 'launch_intro_art.dart';
import 'launch_intro_camera.dart';
import 'launch_intro_projector.dart';

export 'launch_intro_art.dart' show LaunchIntroArt;

/// Opens the app on Android, over whatever is still loading. The mark Android's
/// launch screen left is pressed like a play button, a small picture of the app
/// comes out of it, and the view goes into the picture. In a dark theme the
/// mark is a projector, in a light one an instant camera. Holds before the
/// picture shows for as long as the app is not [ready].
/// Any key or touch skips it, and does nothing else.
class LaunchIntro extends StatefulWidget {
  const LaunchIntro({
    super.key,
    required this.art,
    required this.app,
    required this.ready,
    required this.onDone,
  });

  final LaunchIntroArt art;

  /// The [RepaintBoundary] around the app.
  final GlobalKey app;

  /// The app is there to be shown.
  final bool ready;
  final VoidCallback onDone;

  /// The press, and the beam coming on or the photo sliding out.
  static const opening = Duration(milliseconds: 750);

  /// The picture showing up in the beam or developing, from [_pictureAt] of [opening].
  static const picture = Duration(milliseconds: 370);
  static const _pictureAt = 0.44;

  /// Into the picture, then from the picture to the app itself.
  static const into = Duration(milliseconds: 820);

  @override
  State<LaunchIntro> createState() => _LaunchIntroState();
}

class _LaunchIntroState extends State<LaunchIntro>
    with TickerProviderStateMixin {
  late final _opening = AnimationController(
    vsync: this,
    duration: LaunchIntro.opening,
  )..addListener(_advance);
  late final _showing = AnimationController(
    vsync: this,
    duration: LaunchIntro.picture,
  )..addStatusListener((_) => _advance());
  late final _into = AnimationController(
    vsync: this,
    duration: LaunchIntro.into,
  )..addStatusListener(_arrived);
  final _picture = ValueNotifier<LaunchIntroPicture?>(null);
  bool _skipped = false, _pictured = false, _leaving = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    unawaited(_opening.forward());
  }

  @override
  void didUpdateWidget(LaunchIntro old) {
    super.didUpdateWidget(old);
    if (widget.ready && !old.ready) _advance();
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
    _opening.stop();
    _showing.duration = Motion.hover ~/ 2;
    if (_showing.isAnimating) _showing.forward();
    _into.duration = Motion.hover;
    if (_into.isAnimating) _into.forward();
    _advance();
  }

  void _advance() {
    if (!widget.ready) return;
    if (!_pictured && (_skipped || _opening.value >= LaunchIntro._pictureAt)) {
      _pictured = true;
      // The app's first frames are its slowest; its picture comes after them.
      _afterFrame(
        () => _afterFrame(() {
          _take();
          unawaited(_showing.forward());
          _advance();
        }),
      );
    }
    if (_leaving || _picture.value == null && !_showing.isCompleted) return;
    if (!_skipped && !(_opening.isCompleted && _showing.isCompleted)) return;
    _leaving = true;
    _afterFrame(() {
      // The app has had time to fill in since.
      _take();
      unawaited(_into.forward());
    });
  }

  void _afterFrame(VoidCallback then) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) then();
      })
      ..scheduleFrame();
  }

  void _take() {
    try {
      final app = widget.app.currentContext!.findRenderObject()!;
      final old = _picture.value;
      _picture.value = LaunchIntroPicture.take(
        app as RenderRepaintBoundary,
        MediaQueryData.fromView(View.of(context)).devicePixelRatio,
      );
      old?.dispose();
    } catch (error, stack) {
      // Plain light stands in for it.
      Logger('sentorr.app').info('No picture for the intro', error, stack);
    }
  }

  void _arrived(AnimationStatus status) {
    if (status == AnimationStatus.completed) widget.onDone();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    _opening.dispose();
    _showing.dispose();
    _into.dispose();
    _picture.value?.dispose();
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = widget.art.brightness == Brightness.dark
        ? ProjectorIntroPainter.new
        : CameraIntroPainter.new;
    return ExcludeSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _skip(),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: painter(
              art: widget.art,
              opening: _opening,
              showing: _showing,
              into: _into,
              picture: _picture,
            ),
          ),
        ),
      ),
    );
  }
}
