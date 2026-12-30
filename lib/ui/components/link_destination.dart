import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'motion.dart';

/// Where a link led: scrolls into view after layout, then pulses its
/// outline twice. Reduced motion uses a steady outline for the same brief
/// interval.
class LinkDestination extends StatefulWidget {
  const LinkDestination({
    super.key,
    this.request = true,
    this.onReveal,
    required this.child,
  });

  /// Reveals [child] when first built with one, and again for each new one;
  /// null leaves it be.
  final Object? request;

  /// Asked before revealing; false when it was already answered elsewhere.
  final bool Function()? onReveal;
  final Widget child;

  @override
  State<LinkDestination> createState() => _LinkDestinationState();
}

class _LinkDestinationState extends State<LinkDestination>
    with SingleTickerProviderStateMixin {
  /// Kept above something too tall to centre, so its heading shows too.
  static const _headroom = Space.s96;

  late final _pulse = AnimationController(
    vsync: this,
    duration: Motion.linkHighlight,
  );
  late final _curve = CurvedAnimation(parent: _pulse, curve: Motion.change);
  late final _strength = TweenSequence<double>([
    for (var i = 0; i < 2; i++) ...[
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 1),
    ],
  ]).animate(_curve);
  Timer? _steady;
  bool _highlight = false;

  @override
  void initState() {
    super.initState();
    if (widget.request != null) _schedule();
  }

  @override
  void didUpdateWidget(LinkDestination old) {
    super.didUpdateWidget(old);
    if (widget.request != null && widget.request != old.request) _schedule();
  }

  void _schedule() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && widget.onReveal?.call() != false) unawaited(_reveal());
  });

  Future<void> _reveal() async {
    await Scrollable.ensureVisible(
      context,
      alignment: _alignment(),
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
      curve: Motion.change,
    );
    if (!mounted) return;
    if (reduceMotion(context)) {
      setState(() => _highlight = true);
      _steady?.cancel();
      _steady = Timer(_pulse.duration!, () {
        if (mounted) setState(() => _highlight = false);
      });
    } else {
      unawaited(_pulse.forward(from: 0));
    }
  }

  /// A little above the middle, or near the top when it is too tall.
  double _alignment() {
    const usual = 0.3;
    final viewport = Scrollable.maybeOf(context)?.position.viewportDimension;
    final height = (context.findRenderObject() as RenderBox?)?.size.height;
    if (viewport == null || height == null) return usual;
    final room = viewport - height;
    if (room * usual >= _headroom || room == 0) return usual;
    return room > 0 ? math.min(1, _headroom / room) : _headroom / room;
  }

  @override
  void dispose() {
    _steady?.cancel();
    _curve.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _pulse,
    child: widget.child,
    builder: (context, child) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(
          width: Borders.focus,
          color: Color.lerp(
            context.colors.focus.clear,
            context.colors.focus,
            _highlight ? 1 : _strength.value,
          )!,
        ),
      ),
      child: child,
    ),
  );
}
