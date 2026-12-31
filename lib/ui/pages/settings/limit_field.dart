import 'package:flutter/material.dart';

import '../../components/confirm_dialog.dart';
import '../../shared/theme/theme.dart';
import 'settings_controls.dart';

/// A number with named values, e.g. Unlimited or Off: a dropdown of
/// [presets] plus Custom, and a number field while Custom is chosen.
/// Choosing Custom changes nothing until a number is entered. Values are in
/// the field's own unit.
class LimitField extends StatefulWidget {
  const LimitField({
    super.key,
    required this.value,
    required this.presets,
    required this.example,
    required this.unit,
    required this.onChanged,
    required this.semanticLabel,
    this.allow,
    this.min = 0,
    this.max,
  });

  final int value;

  /// Values with names instead of a number, e.g. {0: 'Unlimited'}.
  final Map<int, String> presets;

  /// Hinted while Custom has no number to start from.
  final int example;
  final String unit;
  final int min;
  final int? max;
  final ValueChanged<int> onChanged;

  /// Asked before a change applies, e.g. to confirm what it would delete;
  /// false leaves the value as it was.
  final Future<bool> Function(int value)? allow;
  final String semanticLabel;

  @override
  State<LimitField> createState() => _LimitFieldState();
}

class _LimitFieldState extends State<LimitField> {
  static const _custom = -1;

  /// Custom stays chosen while its value happens to equal a preset's.
  late bool _customChosen = !widget.presets.containsKey(widget.value);
  bool _asking = false;

  /// Renews the number field, dropping a number that was not allowed.
  int _declined = 0;

  /// Entered as Custom, so a preset's number doesn't leave it.
  int? _entered;

  @override
  void didUpdateWidget(LimitField old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value) return;
    // Follow changes made elsewhere, e.g. a reset to defaults.
    _customChosen =
        !widget.presets.containsKey(widget.value) || widget.value == _entered;
  }

  Future<void> _change(int value, {required bool custom}) async {
    // Asking takes focus from the number field, which then submits again.
    if (_asking) return;
    final LimitField(:allow, :onChanged) = widget;
    if (value != widget.value && allow != null) {
      _asking = true;
      final bool allowed;
      try {
        allowed = await allow(value);
      } finally {
        _asking = false;
      }
      if (!allowed) {
        if (mounted) setState(() => _declined++);
        return;
      }
    }
    _entered = custom ? value : null;
    if (mounted) setState(() => _customChosen = custom);
    onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final max = widget.max;
    final fits = value >= widget.min && (max == null || value <= max);
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: Space.s8,
      runSpacing: Space.s8,
      children: [
        ChoiceField<int>(
          value: _customChosen ? _custom : value,
          options: [...widget.presets.keys, _custom],
          labelOf: (o) => o == _custom ? 'Custom' : widget.presets[o]!,
          onChanged: (o) => o == _custom
              ? setState(() => _customChosen = true)
              : _change(o, custom: false),
          semanticLabel: widget.semanticLabel,
        ),
        if (_customChosen)
          NumberField(
            key: ValueKey(_declined),
            value: fits ? value : null,
            hint: 'e.g. ${widget.example}',
            unit: widget.unit,
            min: widget.min,
            max: max,
            semanticLabel: '${widget.semanticLabel}, custom value',
            onSubmitted: (n) => _change(n, custom: true),
          ),
      ],
    );
  }
}

/// Asks before a lower limit deletes what no longer fits, [what] saying how
/// much and of what; true at once when nothing would go. Shown over the app
/// itself, as leaving a page also submits its fields.
Future<bool> confirmLowerLimit(
  BuildContext context,
  Future<String?> Function() what,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final deleted = await what();
  if (deleted == null) return true;
  if (!navigator.mounted) return false;
  return confirm(
    navigator.context,
    title: 'Lower this limit?',
    message: deleted,
    confirmLabel: 'Lower and delete',
  );
}
