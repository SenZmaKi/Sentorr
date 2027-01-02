import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/commands/sender.dart';
import '../../../sync/live/peer_topics.dart';
import '../../../sync/typing/typing_offer.dart';
import '../../shared/theme/theme.dart';
import '../adaptive_sheet.dart';
import '../buttons.dart';
import '../device_icon.dart';
import '../inputs.dart';

/// Types into [offer]'s field as the viewer types here, until either side
/// is done with it.
Future<void> showTypingSheet(BuildContext context, TypingOffer offer) =>
    showAdaptiveSheet<void>(
      context,
      maxWidth: 480,
      builder: (_) => _TypingSheet(offer),
    );

class _TypingSheet extends ConsumerStatefulWidget {
  const _TypingSheet(this.offer);
  final TypingOffer offer;

  @override
  ConsumerState<_TypingSheet> createState() => _TypingSheetState();
}

class _TypingSheetState extends ConsumerState<_TypingSheet> {
  /// How long a device out of reach may take to come back.
  static const _patience = Duration(seconds: 10);

  late final _typing = RemoteTyping(
    ref.read(commandSenderProvider),
    widget.offer,
  );
  late final _text = TextEditingController(text: widget.offer.field.text);
  final _focus = FocusNode();
  Timer? _leaving;
  String? _problem;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      // It may have gone while this was opening.
      _heard(ref.read(typingOfferProvider));
    });
  }

  void _heard(TypingOffer? offer) {
    final field = offer?.field;
    if (field?.id == widget.offer.field.id) {
      _leaving?.cancel();
      _leaving = null;
      // Typed on the other device meanwhile, or changed by its field.
      if (_typing.isSettled && !field!.obscured && field.text != _text.text) {
        _text.value = TextEditingValue(
          text: field.text,
          selection: TextSelection.collapsed(offset: field.text.length),
        );
      }
      return;
    }
    final linked = ref
        .read(peerTopicsProvider)
        .containsKey(widget.offer.deviceId);
    if (linked) return _close();
    _leaving ??= Timer(_patience, _close);
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.pop(context);
  }

  Future<void> _type(String text) async {
    final result = await _typing.type(text);
    if (!mounted || result.status == CommandStatus.superseded) return;
    setState(() => _problem = result.isDone ? null : _reason(result));
  }

  Future<void> _submit() async {
    final result = await _typing.submit(_text.text);
    if (!mounted) return;
    if (result.isDone) return _close();
    setState(() => _problem = _reason(result));
  }

  String _reason(CommandResult result) =>
      result.reason ?? '${widget.offer.deviceName} did not take that.';

  @override
  void dispose() {
    _leaving?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(typingOfferProvider, (_, offer) => _heard(offer));
    final c = context.colors;
    final TypingOffer(:field, :deviceName, :kind) = widget.offer;
    final keyboard =
        TextInputType.values.elementAtOrNull(field.keyboard) ??
        TextInputType.text;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              deviceIcon(kind),
              size: IconSizes.control,
              color: c.foregroundSecondary,
            ),
            const SizedBox(width: Space.s8),
            Expanded(
              child: Text(
                'Typing on $deviceName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.type.label.copyWith(color: c.foreground),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.s12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: STextField(
                controller: _text,
                focusNode: _focus,
                hint: field.label,
                semanticLabel: field.label,
                errorText: _problem,
                obscureText: field.obscured,
                autocorrect: false,
                // A plain number keyboard may have no decimal point.
                keyboardType: keyboard == TextInputType.number
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : keyboard,
                textInputAction: field.searches
                    ? TextInputAction.search
                    : TextInputAction.done,
                onChanged: (text) => unawaited(_type(text)),
                onSubmitted: (_) => unawaited(_submit()),
              ),
            ),
            const SizedBox(width: Space.s8),
            SButton.primary(
              label: field.searches ? 'Search' : 'Done',
              onPressed: () => unawaited(_submit()),
            ),
          ],
        ),
      ],
    );
  }
}
