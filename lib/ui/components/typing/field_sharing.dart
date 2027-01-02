import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/typing/field_host.dart';
import '../../../sync/typing/shared_field.dart';
import '../field_keys.dart';

/// Offers the text field in [child] to the viewer's other devices while it
/// has focus, on a device that is hard to type on.
class FieldSharing extends StatefulWidget {
  const FieldSharing({
    super.key,
    required this.focusNode,
    required this.label,
    required this.child,
    this.obscured = false,
    this.keyboard,
    this.action,
  });

  final FocusNode focusNode;
  final String label;
  final bool obscured;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final Widget child;

  @override
  State<FieldSharing> createState() => _FieldSharingState();
}

class _FieldSharingState extends State<FieldSharing> implements TypingTarget {
  FieldHost? _host;
  TextEditingController? _controller;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(FieldSharing old) {
    super.didUpdateWidget(old);
    if (old.focusNode == widget.focusNode) return;
    old.focusNode.removeListener(_focusChanged);
    widget.focusNode.addListener(_focusChanged);
    // Not while building, when the field beneath cannot be looked for.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusChanged();
    });
  }

  void _focusChanged() {
    if (!widget.focusNode.hasFocus) return _leave();
    // Fields also work on their own, with no app around them.
    final container = context
        .findAncestorWidgetOfExactType<UncontrolledProviderScope>()
        ?.container;
    if (container == null || !container.read(hardToTypeOnProvider)()) return;
    final editable = editableTextIn(context);
    if (editable == null) return;
    _controller?.removeListener(_textChanged);
    _controller = editable.widget.controller..addListener(_textChanged);
    final host = container.read(fieldHostProvider)..focused(this);
    _host = host;
  }

  void _textChanged() => _host?.changed(this);

  void _leave() {
    _controller?.removeListener(_textChanged);
    _controller = null;
    _host?.left(this);
    _host = null;
  }

  @override
  SharedField describe(String id) => SharedField(
    id: id,
    label: widget.label,
    text: _controller?.text ?? '',
    obscured: widget.obscured,
    keyboard: (widget.keyboard ?? TextInputType.text).index,
    searches: widget.action == TextInputAction.search,
  );

  @override
  void type(String text) {
    // As its keyboard would: through the formatters, and heard by the page.
    editableTextIn(context)?.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );
  }

  @override
  void submit() =>
      editableTextIn(context)
          ?.performAction(widget.action ?? TextInputAction.done);

  @override
  void dispose() {
    widget.focusNode.removeListener(_focusChanged);
    _leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
