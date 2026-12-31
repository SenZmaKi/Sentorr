import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../shared/theme/focus_style.dart';

/// A vertical scroll view for dialogs and panes whose controls sit flush
/// with its sides: with a TV remote it reaches a little past them, so it does
/// not clip a focused control's ring. Its layout is unchanged.
class FocusScroll extends StatelessWidget {
  const FocusScroll({super.key, this.controller, required this.child});

  final ScrollController? controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = context.focusStyle.reach;
    if (!context.focusStyle.lifts) {
      return SingleChildScrollView(controller: controller, child: child);
    }
    return _Outset(
      room: room,
      child: SingleChildScrollView(
        controller: controller,
        padding: EdgeInsets.all(room),
        child: child,
      ),
    );
  }
}

/// Lays its child out [room] larger on every side than it reports.
class _Outset extends SingleChildRenderObjectWidget {
  const _Outset({required this.room, required super.child});

  final double room;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderOutset(room);

  @override
  void updateRenderObject(BuildContext context, _RenderOutset renderObject) =>
      renderObject.room = room;
}

class _RenderOutset extends RenderShiftedBox {
  _RenderOutset(this._room) : super(null);

  double _room;
  set room(double value) {
    if (value == _room) return;
    _room = value;
    markNeedsLayout();
  }

  EdgeInsets get _insets => EdgeInsets.all(_room);

  BoxConstraints _grown(BoxConstraints box) => BoxConstraints(
    minWidth: box.minWidth + _room * 2,
    maxWidth: box.maxWidth + _room * 2,
    minHeight: box.minHeight + _room * 2,
    maxHeight: box.maxHeight + _room * 2,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    _insets.deflateSize(child!.getDryLayout(_grown(constraints))),
  );

  @override
  void performLayout() {
    final child = this.child!
      ..layout(_grown(constraints), parentUsesSize: true);
    size = constraints.constrain(_insets.deflateSize(child.size));
    (child.parentData! as BoxParentData).offset = Offset(-_room, -_room);
  }
}
