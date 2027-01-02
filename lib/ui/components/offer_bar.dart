import 'package:flutter/material.dart';

import '../../sync/device_kind.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';
import 'device_icon.dart';
import 'surface.dart';

/// Something another device makes possible, floating at the top of the page:
/// the device's icon, [text], one [action] and a way to dismiss it.
class OfferBar extends StatelessWidget {
  const OfferBar({
    super.key,
    required this.kind,
    required this.text,
    required this.action,
    required this.actionIcon,
    required this.onAction,
    required this.onDismiss,
  });

  static const _maxWidth = 480.0;

  final DeviceKind? kind;
  final String text, action;
  final IconData actionIcon;
  final VoidCallback onAction, onDismiss;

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
                  deviceIcon(kind),
                  size: IconSizes.control,
                  color: c.foregroundSecondary,
                ),
                const SizedBox(width: Space.s12),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(color: c.foreground),
                  ),
                ),
                const SizedBox(width: Space.s8),
                SButton(label: action, icon: actionIcon, onPressed: onAction),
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
