import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/typing/typing_offer.dart';
import '../../shared/theme/theme.dart';
import '../buttons.dart';
import '../device_icon.dart';
import '../motion.dart';
import '../surface.dart';
import 'typing_sheet.dart';

/// Floats an offer over [child] to type into the field another device has
/// open. The keyboard waits for a press: this device may be in use for
/// something else.
class TypingBarHost extends ConsumerStatefulWidget {
  const TypingBarHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<TypingBarHost> createState() => _TypingBarHostState();
}

class _TypingBarHostState extends ConsumerState<TypingBarHost> {
  /// A remote passes over fields on its way elsewhere.
  static const _delay = Duration(milliseconds: 400);

  Timer? _waiting;
  TypingOffer? _shown;
  String? _dismissed;
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      typingOfferProvider,
      (_, offer) => _offered(offer),
      fireImmediately: true,
    );
  }

  void _offered(TypingOffer? offer) {
    _waiting?.cancel();
    if (offer == null || offer.field.id == _shown?.field.id) {
      if (_shown?.field.id != offer?.field.id) setState(() => _shown = offer);
      return;
    }
    _waiting = Timer(_delay, () => setState(() => _shown = offer));
  }

  Future<void> _type(TypingOffer offer) async {
    setState(() => _typing = true);
    await showTypingSheet(context, offer);
    if (mounted) setState(() => _typing = false);
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offer = _shown;
    final visible = offer != null && !_typing && offer.field.id != _dismissed;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Align(
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: reduceMotion(context) ? Duration.zero : Motion.panel,
            switchInCurve: Motion.enter,
            switchOutCurve: Motion.change,
            child: visible
                ? _Bar(
                    key: ValueKey(offer.field.id),
                    offer: offer,
                    onType: () => unawaited(_type(offer)),
                    onDismiss: () =>
                        setState(() => _dismissed = offer.field.id),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    super.key,
    required this.offer,
    required this.onType,
    required this.onDismiss,
  });

  static const _maxWidth = 480.0;

  final TypingOffer offer;
  final VoidCallback onType, onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(Space.s8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: DepthBox(
            style: context.depth.of(SurfaceDepth.floating),
            radius: Radii.card,
            border: Border.all(color: c.borderStrong),
            padding: const EdgeInsets.fromLTRB(
              Space.s16,
              Space.s8,
              Space.s8,
              Space.s8,
            ),
            child: Row(
              children: [
                Icon(
                  deviceIcon(offer.kind),
                  size: IconSizes.control,
                  color: c.foregroundSecondary,
                ),
                const SizedBox(width: Space.s12),
                Expanded(
                  child: Text(
                    offer.deviceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(color: c.foreground),
                  ),
                ),
                const SizedBox(width: Space.s8),
                SButton(
                  label: 'Type here',
                  icon: Icons.keyboard_rounded,
                  onPressed: onType,
                ),
                SIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Dismiss',
                  onPressed: onDismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
