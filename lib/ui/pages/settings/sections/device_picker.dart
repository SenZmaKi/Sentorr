import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../torrents/network_interfaces.dart';
import '../../../components/buttons.dart';
import '../../../shared/theme/theme.dart';
import '../settings_controls.dart';

/// Any interface, or one of the machine's; a saved one that is down stays
/// listed so it can be seen and changed.
class DevicePicker extends ConsumerWidget {
  const DevicePicker({required this.selected, required this.onChanged});

  final String? selected;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(networkDevicesProvider).value ?? const [];
    final byName = {for (final d in devices) d.name: d};
    final options = <String?>[
      null,
      ...byName.keys,
      if (selected != null && !byName.containsKey(selected)) selected,
    ];
    String labelOf(String? name) {
      if (name == null) return 'Any';
      if (name == NetworkSettings.unreadableInterface) return 'Unreadable';
      return byName.containsKey(name) ? name : '$name (down)';
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SIconButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Find interfaces again',
          onPressed: () => ref.invalidate(networkDevicesProvider),
        ),
        const SizedBox(width: Space.s8),
        ChoiceField<String?>(
          value: selected,
          options: options,
          labelOf: labelOf,
          optionLabelOf: (name) => switch (byName[name]) {
            null => labelOf(name),
            final d => [
              d.name,
              d.address,
              if (d.likelyVpn) 'likely VPN',
            ].join(' · '),
          },
          semanticLabel: 'VPN interface',
          onChanged: onChanged,
        ),
      ],
    );
  }
}
