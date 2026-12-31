import 'package:flutter/material.dart';

import '../../components/inputs.dart';

/// Free text, saved when submitted or left. What [validator] rejects stays
/// to be corrected, with the reason beneath.
class TextSettingField extends StatefulWidget {
  const TextSettingField({
    super.key,
    required this.value,
    this.onSubmitted,
    this.onEdited,
    required this.semanticLabel,
    this.hint,
    this.obscureText = false,
    this.validator,
  });

  final String value;
  final ValueChanged<String>? onSubmitted;

  /// Called with every edit, valid or not, for a form that applies its
  /// fields together.
  final ValueChanged<String>? onEdited;
  final String semanticLabel;
  final String? hint;
  final bool obscureText;
  final String? Function(String)? validator;

  @override
  State<TextSettingField> createState() => _TextSettingFieldState();
}

class _TextSettingFieldState extends State<TextSettingField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();
  String? _error;

  /// Handed over and maybe still saving: leaving the field after pressing
  /// Done must not hand it over again.
  String? _sent;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(TextSettingField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != old.value) {
      _controller.text = widget.value;
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _value =>
      widget.obscureText ? _controller.text : _controller.text.trim();

  void _commit() {
    final value = _value;
    final edited = widget.onEdited != null || value != widget.value;
    final error = edited ? widget.validator?.call(value) : null;
    if (error != _error) setState(() => _error = error);
    if (error != null || value == widget.value || value == _sent) return;
    widget.onSubmitted?.call(_sent = value);
  }

  @override
  Widget build(BuildContext context) {
    return STextField(
      controller: _controller,
      focusNode: _focus,
      width: 200,
      technical: !widget.obscureText,
      hint: widget.hint,
      obscureText: widget.obscureText,
      semanticLabel: widget.semanticLabel,
      errorText: _error,
      onChanged: (_) {
        _sent = null;
        if (_error != null) setState(() => _error = null);
        widget.onEdited?.call(_value);
      },
      onTapOutside: (_) => _focus.unfocus(),
      onSubmitted: (_) => _commit(),
    );
  }
}
