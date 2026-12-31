import 'dart:async';

import 'package:flutter/widgets.dart';

/// Decides when a floating preview is finished with. Whatever is opened
/// from it (a menu, a sheet, a confirmation) holds it open, so the controls
/// that opened it stay alive until the viewer is done; an action taken in it
/// then closes it.
class PreviewHost extends StatefulWidget {
  const PreviewHost({
    super.key,
    required this.onDone,
    this.onHeld,
    required this.child,
  });

  /// An action ran and nothing it opened is still in use.
  final VoidCallback onDone;

  /// Something opened from the preview came into use, or the last went.
  final ValueChanged<bool>? onHeld;
  final Widget child;

  /// Keeps the preview around [context] open until the returned callback
  /// runs. Does nothing outside a preview.
  static VoidCallback hold(BuildContext context) =>
      _of(context)?._hold() ?? () {};

  /// Notes that an action in the preview around [context] is running.
  static void acted(BuildContext context) => _of(context)?._act();

  static _PreviewHostState? _of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Scope>()?.state;

  @override
  State<PreviewHost> createState() => _PreviewHostState();
}

class _PreviewHostState extends State<PreviewHost> {
  int _holds = 0;
  bool _acted = false;

  VoidCallback _hold() {
    // The action only opened something: that decides what happens next.
    _acted = false;
    if (_holds++ == 0) widget.onHeld?.call(true);
    var held = true;
    return () {
      if (!held) return;
      held = false;
      _holds--;
      if (!mounted || _holds > 0) return;
      widget.onHeld?.call(false);
      _settle();
    };
  }

  void _act() {
    _acted = true;
    // Once the action has had its chance to open something.
    scheduleMicrotask(_settle);
  }

  void _settle() {
    if (!mounted || !_acted || _holds > 0) return;
    _acted = false;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) =>
      _Scope(state: this, child: widget.child);
}

class _Scope extends InheritedWidget {
  const _Scope({required this.state, required super.child});

  final _PreviewHostState state;

  @override
  bool updateShouldNotify(_Scope old) => old.state != state;
}
