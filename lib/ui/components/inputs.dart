import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'field_keys.dart';
import 'focus_frame.dart';
import 'surface.dart';
import 'typing/field_sharing.dart';

/// Raised text input with a focus border and inline error text. A TV remote
/// passes over it like a button: Select starts typing ([FieldKeys]).
class STextField extends StatefulWidget {
  const STextField({
    super.key,
    this.controller,
    this.hint,
    this.semanticLabel,
    this.prefixIcon,
    this.errorText,
    this.width,
    this.technical = false,
    this.textAlign = TextAlign.start,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.keyboardType,
    this.inputFormatters,
    this.textInputAction,
    this.trailing,
    this.obscureText = false,
    this.onTapOutside,
    this.autocorrect = true,
  });

  final TextEditingController? controller;
  final String? hint;
  final String? semanticLabel;
  final IconData? prefixIcon;
  final String? errorText;
  final double? width;

  /// Numbers, sizes and paths use the technical role.
  final bool technical;
  final TextAlign textAlign;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Caller-owned; the field makes its own when omitted.
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;

  /// Inline action after the text, e.g. a clear button.
  final Widget? trailing;

  /// Hides what is typed, e.g. a password.
  final bool obscureText;

  /// Null keeps the platform's behaviour: a touch elsewhere keeps focus.
  final TapRegionCallback? onTapOutside;

  /// Off for names a keyboard would "correct", e.g. titles.
  final bool autocorrect;

  @override
  State<STextField> createState() => _STextFieldState();
}

class _STextFieldState extends State<STextField> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(STextField old) {
    super.didUpdateWidget(old);
    if (old.focusNode == widget.focusNode) return;
    (old.focusNode ?? _ownFocus)?.removeListener(_onFocus);
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hasError = widget.errorText != null;
    final focused = _focus.hasFocus;
    final borderColor = hasError
        ? c.error
        : focused
        ? c.focus
        : c.borderControl;
    // For a TV remote the ring goes around the field, as on any control.
    final lifts = context.focusStyle.lifts;
    final textStyle =
        (widget.technical ? context.type.technical : context.type.bodySmall)
            .copyWith(color: c.foreground);
    return SizedBox(
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FocusFrame(
            focused: focused && lifts,
            radius: Radii.control,
            child: DepthBox(
              style: context.depth.of(SurfaceDepth.raised),
              radius: Radii.control,
              minHeight: context.density.control,
              border: Border.all(
                color: borderColor,
                width: (focused && !lifts) || hasError
                    ? Borders.focus
                    : Borders.edge,
              ),
              padding: const EdgeInsets.symmetric(horizontal: Space.s12),
              child: Row(
                children: [
                  if (widget.prefixIcon != null) ...[
                    Icon(
                      widget.prefixIcon,
                      size: IconSizes.metadata,
                      color: c.foregroundMuted,
                    ),
                    const SizedBox(width: Space.s8),
                  ],
                  Expanded(
                    child: Semantics(
                      label: widget.semanticLabel,
                      textField: true,
                      child: FieldSharing(
                        focusNode: _focus,
                        label: widget.semanticLabel ?? widget.hint ?? '',
                        obscured: widget.obscureText,
                        keyboard: widget.keyboardType,
                        action: widget.textInputAction,
                        child: FieldKeys(
                          focusNode: _focus,
                          builder: (context, keys) => TextField(
                            controller: widget.controller,
                            readOnly: keys.readOnly,
                            onTap: keys.onTap,
                            onEditingComplete: keys.onEditingComplete,
                            focusNode: _focus,
                            // Its handles are for a finger.
                            enableInteractiveSelection:
                                context.input != InputMode.remote,
                            style: textStyle,
                            textAlign: widget.textAlign,
                            cursorColor: c.foreground,
                            cursorWidth: 1.5,
                            onChanged: widget.onChanged,
                            onSubmitted: widget.onSubmitted,
                            keyboardType: widget.keyboardType,
                            inputFormatters: widget.inputFormatters,
                            textInputAction: widget.textInputAction,
                            obscureText: widget.obscureText,
                            onTapOutside: widget.onTapOutside,
                            autocorrect: widget.autocorrect,
                            decoration: InputDecoration.collapsed(
                              hintText: widget.hint,
                              hintStyle: textStyle.copyWith(
                                color: c.foregroundMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.trailing != null) ...[
                    const SizedBox(width: Space.s8),
                    widget.trailing!,
                  ],
                ],
              ),
            ),
          ),
          if (hasError) ...[
            const SizedBox(height: Space.s4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: IconSizes.metadata,
                  color: c.error,
                ),
                const SizedBox(width: Space.s4),
                Flexible(
                  child: Text(
                    widget.errorText!,
                    style: context.type.caption.copyWith(color: c.error),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
