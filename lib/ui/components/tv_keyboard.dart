import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'adaptive_sheet.dart';
import 'buttons.dart';
import 'interactive.dart';
import 'surface.dart';

/// Opens a D-pad-friendly on-screen keyboard for TV remotes.
/// Returns the submitted text, or `null` if cancelled with Back/Cancel.
Future<String?> showTvKeyboard(
  BuildContext context, {
  required String initialText,
  String? hint,
  String submitLabel = 'Done',
  bool numericOnly = false,
  bool obscureText = false,
}) => showAdaptiveSheet<String>(
  context,
  maxWidth: numericOnly ? 420 : 680,
  builder: (_) => _TvKeyboard(
    initialText: initialText,
    hint: hint,
    submitLabel: submitLabel,
    numericOnly: numericOnly,
    obscureText: obscureText,
  ),
);

class _TvKeyboard extends StatefulWidget {
  const _TvKeyboard({
    required this.initialText,
    this.hint,
    required this.submitLabel,
    required this.numericOnly,
    required this.obscureText,
  });

  final String initialText;
  final String? hint;
  final String submitLabel;
  final bool numericOnly;
  final bool obscureText;

  @override
  State<_TvKeyboard> createState() => _TvKeyboardState();
}

class _TvKeyboardState extends State<_TvKeyboard> {
  static const _alphaRows = [
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
    ['z', 'x', 'c', 'v', 'b', 'n', 'm'],
  ];

  static const _symbolRows = [
    ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
    ['-', '/', ':', ';', '(', ')', '&', '@', '"'],
    ['.', ',', '?', '!', "'", '_', '+', '='],
  ];

  static const _numpadRows = [
    ['1', '2', '3', '4', '5'],
    ['6', '7', '8', '9', '0'],
  ];

  late String _text = widget.initialText;
  bool _upper = false;
  bool _symbols = false;

  void _append(String ch) => setState(() {
    _text += ch;
    if (_upper) _upper = false;
  });

  void _backspace() {
    if (_text.isEmpty) return;
    final runes = _text.runes.toList();
    runes.removeLast();
    setState(() => _text = String.fromCharCodes(runes));
  }

  void _clear() {
    if (_text.isEmpty) return;
    setState(() => _text = '');
  }

  void _submit() => Navigator.of(context).pop(_text);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final preview = _text.isEmpty
        ? (widget.hint ?? '')
        : widget.obscureText
        ? '•' * _text.runes.length
        : _text;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DepthBox(
          style: context.depth.of(SurfaceDepth.inset),
          radius: Radii.control,
          border: Border.all(color: c.borderStrong),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.s16,
            vertical: Space.s12,
          ),
          child: Text(
            _text.isEmpty ? preview : '$preview|',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.body.copyWith(
              color: _text.isEmpty ? c.foregroundMuted : c.foreground,
            ),
          ),
        ),
        const SizedBox(height: Space.s16),
        if (widget.numericOnly) ..._buildNumpad() else ..._buildQwerty(),
      ],
    );
  }

  List<Widget> _buildNumpad() => [
    for (var r = 0; r < _numpadRows.length; r++) ...[
      Row(
        spacing: Space.s8,
        children: [
          for (var i = 0; i < _numpadRows[r].length; i++)
            Expanded(
              child: _KeyButton(
                label: _numpadRows[r][i],
                autofocus: r == 0 && i == 0,
                onTap: () => _append(_numpadRows[r][i]),
              ),
            ),
        ],
      ),
      const SizedBox(height: Space.s8),
    ],
    const SizedBox(height: Space.s4),
    Row(
      spacing: Space.s8,
      children: [
        Expanded(
          child: _KeyButton(
            icon: Icons.backspace_outlined,
            semanticLabel: 'Backspace',
            onTap: _backspace,
          ),
        ),
        Expanded(
          child: _KeyButton(label: 'Clear', onTap: _clear),
        ),
        Expanded(
          flex: 2,
          child: SButton.primary(label: widget.submitLabel, onPressed: _submit),
        ),
      ],
    ),
  ];

  List<Widget> _buildQwerty() {
    final rows = _symbols ? _symbolRows : _alphaRows;
    return [
      for (var r = 0; r < rows.length; r++) ...[
        Row(
          spacing: Space.s8,
          children: [
            if (r == 2 && !_symbols)
              Expanded(
                flex: 2,
                child: _KeyButton(
                  icon: _upper
                      ? Icons.keyboard_capslock_rounded
                      : Icons.arrow_upward_rounded,
                  semanticLabel: _upper ? 'Lowercase' : 'Uppercase',
                  selected: _upper,
                  onTap: () => setState(() => _upper = !_upper),
                ),
              ),
            for (var i = 0; i < rows[r].length; i++)
              Expanded(
                child: _KeyButton(
                  label: !_symbols && _upper
                      ? rows[r][i].toUpperCase()
                      : rows[r][i],
                  autofocus: r == 0 && i == 0,
                  onTap: () => _append(
                    !_symbols && _upper ? rows[r][i].toUpperCase() : rows[r][i],
                  ),
                ),
              ),
            if (r == 2)
              Expanded(
                flex: 2,
                child: _KeyButton(
                  icon: Icons.backspace_outlined,
                  semanticLabel: 'Backspace',
                  onTap: _backspace,
                ),
              ),
          ],
        ),
        const SizedBox(height: Space.s8),
      ],
      const SizedBox(height: Space.s4),
      Row(
        spacing: Space.s8,
        children: [
          Expanded(
            flex: 2,
            child: _KeyButton(
              label: _symbols ? 'abc' : '123',
              onTap: () => setState(() => _symbols = !_symbols),
            ),
          ),
          Expanded(
            flex: 4,
            child: _KeyButton(label: 'Space', onTap: () => _append(' ')),
          ),
          Expanded(
            flex: 2,
            child: _KeyButton(label: 'Clear', onTap: _clear),
          ),
          Expanded(
            flex: 3,
            child: SButton.primary(
              label: widget.submitLabel,
              onPressed: _submit,
            ),
          ),
        ],
      ),
    ];
  }
}

class _KeyButton extends StatelessWidget {
  const _KeyButton({
    this.label,
    this.icon,
    this.semanticLabel,
    this.selected = false,
    this.autofocus = false,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String? semanticLabel;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final raised = context.depth.of(SurfaceDepth.raised);
    return Interactive(
      onTap: onTap,
      autofocus: autofocus,
      selected: selected,
      semanticLabel: semanticLabel ?? label,
      builder: (context, s) => DepthBox(
        style: s.pressed
            ? raised.pressed(c.statePressed)
            : s.hovered || s.focused
            ? raised.hovered()
            : raised,
        radius: Radii.control,
        minHeight: ControlHeights.touch,
        border: Border.all(color: selected ? c.focus : c.borderControl),
        child: Center(
          child: icon != null
              ? Icon(icon, size: IconSizes.control, color: c.foreground)
              : Text(
                  label ?? '',
                  maxLines: 1,
                  style: context.type.label.copyWith(color: c.foreground),
                ),
        ),
      ),
    );
  }
}
