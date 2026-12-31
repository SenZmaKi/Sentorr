import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'motion.dart';

/// Scrolling text a keyboard or remote can read through: it takes focus,
/// and arrows and paging keys move it until its end, where the arrows pass
/// focus on again.
class ReadingScroll extends StatefulWidget {
  const ReadingScroll({
    super.key,
    required this.child,
    this.autofocus = true,
    this.label = 'Text',
  });

  final Widget child;
  final bool autofocus;

  /// Names the region to a screen reader.
  final String label;

  @override
  State<ReadingScroll> createState() => _ReadingScrollState();
}

class _ReadingScrollState extends State<ReadingScroll> {
  final _scroll = ScrollController();
  bool _focused = false;

  // It is focused from the start; the ring waits for someone using keys.
  bool _keyed = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || !node.hasPrimaryFocus || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final p = _scroll.position;
    final page = p.viewportDimension * 0.9;
    final by = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowDown => 80.0,
      LogicalKeyboardKey.arrowUp => -80.0,
      LogicalKeyboardKey.pageDown || LogicalKeyboardKey.space => page,
      LogicalKeyboardKey.pageUp => -page,
      LogicalKeyboardKey.home => -p.maxScrollExtent,
      LogicalKeyboardKey.end => p.maxScrollExtent,
      _ => 0.0,
    };
    if (by == 0) return KeyEventResult.ignored;
    if (!_keyed) setState(() => _keyed = true);
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return KeyEventResult.ignored;
    if (reduceMotion(context)) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(to, duration: Motion.hover, curve: Motion.change);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autofocus,
    onKeyEvent: _key,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: Semantics(
      label: widget.label,
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.control),
          border: Border.all(
            width: context.focusStyle.ring,
            color: _focused && (_keyed || context.input == InputMode.remote)
                ? context.colors.focus
                : context.colors.focus.clear,
          ),
        ),
        child: SingleChildScrollView(controller: _scroll, child: widget.child),
      ),
    ),
  );
}
