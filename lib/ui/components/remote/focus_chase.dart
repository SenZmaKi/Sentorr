import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../shared/theme/tokens.dart';
import 'focus_group.dart';
import 'focus_item.dart';
import 'focus_reveal.dart';

/// Goes after an item its lazy list has not built: scrolls to where it will
/// be, frame by frame, and focuses it there. Presses meanwhile count from
/// [pending], so holding a key never drops a step or leaves the group.
class FocusChase {
  FocusChase(this._group);

  final FocusGroupState _group;

  /// The item on its way to being focused.
  int? get pending => _pending;
  int? _pending;
  bool _running = false;
  int _tries = 0;

  /// Frames to wait for one item before giving up on it.
  static const _patience = 12;

  void start(int index) {
    _pending = index;
    _tries = 0;
    if (_running) return;
    _running = true;
    _next();
  }

  void stop() => _pending = null;

  void _next() {
    final index = _pending;
    if (index == null ||
        !_group.mounted ||
        index >= _group.count ||
        _tries++ > _patience) {
      _pending = null;
      _running = false;
      return;
    }
    final item = _group.itemAt(index);
    if (item != null && item.laidOut) {
      _pending = null;
      _running = false;
      final focused = FocusManager.instance.primaryFocus?.context;
      if (item.focused && focused != null) {
        // It moved with its focus.
        revealFocused(focused);
      } else {
        item.target?.requestFocus();
      }
      return;
    }
    _scrollTowards(index);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _next())
      ..scheduleFrame();
  }

  /// Items are taken to be evenly spaced, which corrects itself as nearer
  /// ones are built.
  void _scrollTowards(int index) {
    int lineOf(FocusItemState item) => item.widget.index ~/ _group.columns;
    final line = index ~/ _group.columns;
    final built = [
      for (final item in _group.items)
        if (item.laidOut) item,
    ]..sort((a, b) => a.widget.index.compareTo(b.widget.index));
    if (built.isEmpty) return;
    final near =
        (lineOf(built.first) - line).abs() < (lineOf(built.last) - line).abs()
        ? built.first
        : built.last;
    final far = near == built.first ? built.last : built.first;
    final position = Scrollable.maybeOf(
      near.context,
      axis: _group.axis,
    )?.position;
    final at = _offsetOf(near);
    if (position == null || at == null) return;
    final lines = lineOf(near) - lineOf(far);
    final box = near.context.findRenderObject()! as RenderBox;
    final pitch = lines == 0
        ? (_group.axis == Axis.horizontal ? box.size.width : box.size.height) +
              Space.s16
        : (at - (_offsetOf(far) ?? at)) / lines;
    // A little short of the edge, so it is well within what gets built.
    final to =
        at + (line - lineOf(near)) * pitch - position.viewportDimension * 0.25;
    position.jumpTo(
      to.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  double? _offsetOf(FocusItemState item) {
    final target = item.context.findRenderObject();
    return RenderAbstractViewport.maybeOf(target)
        ?.getOffsetToReveal(target!, 0)
        .offset;
  }
}
