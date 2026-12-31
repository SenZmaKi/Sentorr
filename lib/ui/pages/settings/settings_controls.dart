import 'package:flutter/material.dart';

import '../../components/inputs.dart';
import '../../components/select.dart';
import '../../shared/theme/theme.dart';

/// A whole number with its unit, saved when submitted or left. One outside
/// [min]–[max] stays to be corrected, with the reason beneath; clearing the
/// field restores the saved number.
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.unit,
    required this.onSubmitted,
    required this.semanticLabel,
    this.min = 0,
    this.max,
    this.hint,
  });

  /// Null leaves the field empty until a number is entered.
  final int? value;
  final String unit;
  final int min;
  final int? max;
  final ValueChanged<int> onSubmitted;
  final String semanticLabel;
  final String? hint;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final _controller = TextEditingController(text: _saved);
  final _focus = FocusNode();
  String? _error;

  /// Handed over and maybe still saving: leaving the field after pressing
  /// Done must not hand it over again.
  int? _sent;

  String get _saved => '${widget.value ?? ''}';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != old.value) {
      _controller.text = _saved;
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String? _problem(int? number) {
    if (number == null) return 'Enter a whole number.';
    final max = widget.max;
    if (number >= widget.min && (max == null || number <= max)) return null;
    return max == null
        ? 'Enter at least ${widget.min} ${widget.unit}.'
        : 'Enter ${widget.min} to $max ${widget.unit}.';
  }

  void _commit() {
    final text = _controller.text.trim();
    final number = int.tryParse(text);
    final blank = text.isEmpty;
    final error = blank ? null : _problem(number);
    if (error != _error) setState(() => _error = error);
    if (error != null) return;
    _controller.text = blank ? _saved : '$number';
    if (blank || number == widget.value || number == _sent) return;
    widget.onSubmitted(_sent = number!);
  }

  @override
  Widget build(BuildContext context) {
    return STextField(
      controller: _controller,
      focusNode: _focus,
      width: 160,
      technical: true,
      textAlign: TextAlign.end,
      hint: widget.hint,
      errorText: _error,
      semanticLabel: widget.semanticLabel,
      keyboardType: TextInputType.number,
      onChanged: (_) {
        _sent = null;
        if (_error != null) setState(() => _error = null);
      },
      onTapOutside: (_) => _focus.unfocus(),
      onSubmitted: (_) => _commit(),
      trailing: Padding(
        padding: const EdgeInsets.only(left: Space.s8),
        child: Text(
          widget.unit,
          style: context.type.bodySmall.copyWith(
            color: context.colors.foregroundMuted,
          ),
        ),
      ),
    );
  }
}

/// One choice from a short list, in a fixed-width dropdown.
class ChoiceField<T> extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.value,
    required this.options,
    required this.labelOf,
    this.optionLabelOf,
    required this.onChanged,
    required this.semanticLabel,
    this.width = 168,
  });

  final T value;
  final List<T> options;
  final String Function(T) labelOf;

  /// The menu's wording when it says more than the field has room for.
  final String Function(T)? optionLabelOf;
  final ValueChanged<T> onChanged;
  final String semanticLabel;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: SSelect<T>(
        options: options,
        selected: {value},
        labelOf: labelOf,
        optionLabelOf: optionLabelOf,
        onSelected: onChanged,
        semanticLabel: semanticLabel,
      ),
    );
  }
}

const megabyte = 1024 * 1024;
const gigabyte = 1024 * megabyte;
