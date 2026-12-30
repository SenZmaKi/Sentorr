import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../torrents/route_status.dart';
import '../../components/network_settings_button.dart';
import '../../shared/theme/theme.dart';

/// Why no download moves while the VPN or proxy is down; nothing otherwise.
class RouteNotice extends ConsumerWidget {
  const RouteNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problem = ref.watch(torrentRouteProblemProvider);
    if (problem == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.s12, 0, Space.s12, Space.s12),
      child: Wrap(
        spacing: Space.s12,
        runSpacing: Space.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            problem,
            style: context.type.bodySmall.copyWith(
              color: context.colors.foreground,
            ),
          ),
          const NetworkSettingsButton(),
        ],
      ),
    );
  }
}
