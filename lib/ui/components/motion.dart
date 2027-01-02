import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';

/// Whether the platform asked to remove nonessential animation.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// How long a selection pill takes to glide to another item. With a remote it
/// is there at once, as the focus ring is: one trailing the other looks broken.
Duration pillGlide(BuildContext context) =>
    reduceMotion(context) || context.input == InputMode.remote
    ? Duration.zero
    : Motion.reveal;

/// Fades content up into place once, when first built. [delay] staggers
/// siblings; it runs inside one controller so no timers outlive the widget.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = Space.s12,
    this.shift = 0,
    this.duration = Motion.reveal,
    this.animate = true,
    this.onDone,
  });

  final Widget child;
  final Duration delay;

  /// Vertical distance travelled while fading in.
  final double offset;

  /// Sideways distance travelled; with [offset] it makes a diagonal climb.
  final double shift;

  /// How long the entrance itself takes, after [delay].
  final Duration duration;

  /// False when the entrance already played; the child just shows.
  final bool animate;

  /// Called once the entrance has played.
  final VoidCallback? onDone;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.delay + widget.duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone?.call();
        });
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMicroseconds / _controller.duration!.inMicroseconds,
      1,
      curve: Motion.enter,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (!widget.animate || reduceMotion(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _t.value,
      child: Transform.translate(
        offset: Offset(
          (1 - _t.value) * widget.shift,
          (1 - _t.value) * widget.offset,
        ),
        child: child,
      ),
    ),
  );
}

/// Remembers which entrances already played below it, so content that a
/// lazy list rebuilds after scrolling back does not replay them. Keys are
/// the caller's, e.g. a row's title and a tile's index.
class RevealMemory extends StatefulWidget {
  const RevealMemory({super.key, required this.child});

  final Widget child;

  /// The nearest memory's played keys, or null without one.
  static Set<Object>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RevealScope>()?.played;

  @override
  State<RevealMemory> createState() => _RevealMemoryState();
}

class _RevealMemoryState extends State<RevealMemory> {
  final _played = <Object>{};

  @override
  Widget build(BuildContext context) =>
      _RevealScope(played: _played, child: widget.child);
}

class _RevealScope extends InheritedWidget {
  const _RevealScope({required this.played, required super.child});

  final Set<Object> played;

  @override
  bool updateShouldNotify(_RevealScope old) => false;
}

/// Slow push-in on artwork while [active]; restarts each time it becomes
/// active. Finite per activation, and still under reduced motion.
class KenBurns extends StatefulWidget {
  const KenBurns({
    super.key,
    required this.active,
    required this.duration,
    required this.child,
    this.scale = 1.08,
    this.focus = const Alignment(0.2, -0.3),
  });

  final bool active;
  final Duration duration;
  final Widget child;
  final double scale;

  /// The point the zoom moves toward; faces tend to sit upper-centre.
  final Alignment focus;

  @override
  State<KenBurns> createState() => _KenBurnsState();
}

class _KenBurnsState extends State<KenBurns>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(restart: false);
  }

  @override
  void didUpdateWidget(KenBurns old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync(restart: widget.active);
  }

  void _sync({required bool restart}) {
    if (!widget.active || reduceMotion(context)) {
      _controller.stop();
      if (reduceMotion(context)) _controller.value = 0;
      return;
    }
    if (restart) {
      _controller.forward(from: 0);
    } else if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    // Keep the artwork's display list stable while only its transform moves.
    child: RepaintBoundary(child: widget.child),
    builder: (context, child) => Transform.scale(
      scale:
          1 + (widget.scale - 1) * Curves.easeOut.transform(_controller.value),
      alignment: widget.focus,
      child: child,
    ),
  );
}
