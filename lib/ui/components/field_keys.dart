import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/layout/adaptive.dart';

/// The text field's own state beneath [context], if it is there.
EditableTextState? editableTextIn(BuildContext context) {
  EditableTextState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element case StatefulElement(state: final EditableTextState state)) {
      found = state;
    } else {
      element.visitChildren(visit);
    }
  }

  context.visitChildElements(visit);
  return found;
}

/// How a text field behaves under [FieldKeys] just now.
typedef FieldState = ({
  bool readOnly,
  VoidCallback? onTap,
  VoidCallback? onEditingComplete,
});

/// Lets a TV remote pass over a text field. Focus alone only highlights it,
/// raising no keyboard; Select starts typing. Up and Down always leave, and
/// so do Left and Right unless there is text that way to move through.
/// Submitting ends typing but keeps focus. Other inputs are untouched.
class FieldKeys extends StatefulWidget {
  const FieldKeys({super.key, required this.focusNode, required this.builder});

  final FocusNode focusNode;
  final Widget Function(BuildContext context, FieldState state) builder;

  @override
  State<FieldKeys> createState() => _FieldKeysState();
}

class _FieldKeysState extends State<FieldKeys> {
  bool _typing = false;

  void _type(bool typing) {
    if (_typing != typing && mounted) setState(() => _typing = typing);
  }

  EditableTextState? get _editable => editableTextIn(context);

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final node = widget.focusNode;
    if (context.input != InputMode.remote ||
        event is KeyUpEvent ||
        !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        node.focusInDirection(TraversalDirection.up);
      case LogicalKeyboardKey.arrowDown:
        node.focusInDirection(TraversalDirection.down);
      case LogicalKeyboardKey.arrowLeft when !_textTowards(-1):
        node.focusInDirection(TraversalDirection.left);
      case LogicalKeyboardKey.arrowRight when !_textTowards(1):
        node.focusInDirection(TraversalDirection.right);
      case LogicalKeyboardKey.select || LogicalKeyboardKey.gameButtonA:
        _start();
      case LogicalKeyboardKey.enter when !_typing:
        _start();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _start() {
    // The keyboard may have been closed with Back while still typing.
    if (_typing) _editable?.requestKeyboard();
    _type(true);
  }

  /// Whether the caret, while typing, has text that way to move through.
  bool _textTowards(int direction) {
    final value = _editable?.textEditingValue;
    if (!_typing || value == null || !value.selection.isValid) return false;
    if (!value.selection.isCollapsed) return true;
    final at = value.selection.extentOffset;
    return direction < 0 ? at > 0 : at < value.text.length;
  }

  void _done() {
    _editable?.widget.controller.clearComposing();
    _type(false);
  }

  @override
  Widget build(BuildContext context) {
    final remote = context.input == InputMode.remote;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _key,
      onFocusChange: (focused) {
        if (!focused) _type(false);
      },
      child: widget.builder(context, (
        readOnly: remote && !_typing,
        onTap: remote ? _start : null,
        onEditingComplete: remote ? _done : null,
      )),
    );
  }
}
