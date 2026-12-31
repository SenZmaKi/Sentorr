import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Passes scrolling done over a floating card on to the lists around
/// [context], which the card covers.
class ScrollBeneath {
  ScrollBeneath(this.context);

  final BuildContext context;
  Drag? _drag;
  Axis? _axis;
  VelocityTracker? _speed;

  /// The nearest list along [axis] with somewhere to go.
  ScrollPosition? _along(Axis axis) {
    var list = context.mounted ? Scrollable.maybeOf(context) : null;
    while (list != null) {
      final p = list.position;
      if (p.axis == axis && p.maxScrollExtent > p.minScrollExtent) return p;
      list = Scrollable.maybeOf(list.context);
    }
    return null;
  }

  static Axis _main(Offset d) =>
      d.dx.abs() > d.dy.abs() ? Axis.horizontal : Axis.vertical;

  static double _part(Offset d, Axis axis) =>
      axis == Axis.horizontal ? d.dx : d.dy;

  void wheel(PointerScrollEvent e) {
    // Shift turns a wheel sideways, as it does over the list itself.
    final delta = HardwareKeyboard.instance.isShiftPressed
        ? Offset(e.scrollDelta.dy, e.scrollDelta.dx)
        : e.scrollDelta;
    if (delta == Offset.zero) return;
    final axis = _main(delta);
    _along(axis)?.pointerScroll(_part(delta, axis));
  }

  void panStart(PointerPanZoomStartEvent e) {
    _drag?.cancel();
    _drag = null;
    _speed = VelocityTracker.withKind(e.kind);
  }

  void panUpdate(PointerPanZoomUpdateEvent e) {
    _speed?.addPosition(e.timeStamp, e.pan);
    if (e.panDelta == Offset.zero) return;
    if (_drag == null) {
      _axis = _main(e.panDelta);
      _drag = _along(
        _axis!,
      )?.drag(DragStartDetails(globalPosition: e.position), () => _drag = null);
    }
    final by = _part(e.panDelta, _axis!);
    _drag?.update(
      DragUpdateDetails(
        globalPosition: e.position,
        delta: _axis == Axis.horizontal ? Offset(by, 0) : Offset(0, by),
        primaryDelta: by,
      ),
    );
  }

  void panEnd(PointerPanZoomEndEvent e) {
    final axis = _axis;
    if (axis == null) return;
    final speed = _part(
      _speed?.getVelocity().pixelsPerSecond ?? Offset.zero,
      axis,
    );
    _drag?.end(
      DragEndDetails(
        velocity: Velocity(
          pixelsPerSecond: axis == Axis.horizontal
              ? Offset(speed, 0)
              : Offset(0, speed),
        ),
        primaryVelocity: speed,
      ),
    );
    _drag = null;
    _axis = null;
  }
}
