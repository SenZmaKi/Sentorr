import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/app_lifecycle.dart';
import '../../../sync/models.dart';
import '../../../sync/nearby_offer.dart';
import '../../../sync/pairing.dart';
import '../../pages/settings/sections/pairing_sheet.dart';
import '../../shared/theme/theme.dart';
import '../motion.dart';
import '../offer_bar.dart';

/// Offers over [child] to add a device that turned up on this network, and
/// shows the code when one asks to pair with this device.
class NearbyHost extends ConsumerStatefulWidget {
  const NearbyHost({super.key, required this.enabled, required this.child});

  /// Off while something covers the pages, such as the player.
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<NearbyHost> createState() => _NearbyHostState();
}

class _NearbyHostState extends ConsumerState<NearbyHost> {
  /// Paired devices just started may still be on their way to telling this
  /// one of it.
  static const _delay = Duration(seconds: 3);

  Timer? _waiting;
  NearbyDevice? _shown;
  late final PairingNotifier _pairing;

  @override
  void initState() {
    super.initState();
    _pairing = ref.read(pairingProvider.notifier)..canAsk = _canAsk;
    ref
      ..listenManual(
        nearbyOfferProvider,
        (_, offer) => _offered(offer),
        fireImmediately: true,
      )
      ..listenManual(pairingProvider, (_, pairing) {
        if (pairing is! PairingCompare || _pairing.attended) return;
        unawaited(showPairingSheet(context, ref, asked: true));
      });
  }

  bool _canAsk() =>
      mounted &&
      widget.enabled &&
      !_pairing.attended &&
      switch (ref.read(AppLifecycleNotifier.provider)) {
        // A desktop window without focus is still in sight.
        AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  void _offered(NearbyDevice? offer) {
    _waiting?.cancel();
    if (offer == null || offer.id == _shown?.id) {
      if (_shown != offer) setState(() => _shown = offer);
      return;
    }
    _waiting = Timer(_delay, () => setState(() => _shown = offer));
  }

  @override
  void dispose() {
    _waiting?.cancel();
    _pairing.canAsk = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.enabled ? _shown : null;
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
            child: offer == null
                ? const SizedBox.shrink()
                : OfferBar(
                    key: ValueKey(offer.id),
                    kind: offer.kind,
                    text: '${offer.name} is nearby',
                    action: 'Add',
                    actionIcon: Icons.add_rounded,
                    onAction: () =>
                        unawaited(showPairingSheet(context, ref, join: offer)),
                    onDismiss: () => unawaited(
                      ref.read(nearbyDismissalsProvider.notifier).add(offer.id),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
