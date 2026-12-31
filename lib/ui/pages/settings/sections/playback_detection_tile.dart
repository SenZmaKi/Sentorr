import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/compatibility_probe.dart';
import '../../../../player/session.dart';
import '../../../components/buttons.dart';
import '../settings_group.dart';
import '../settings_search.dart';
import 'playback_detection.dart';

class PlaybackDetectionTile extends ConsumerWidget
    implements SettingsSearchable {
  const PlaybackDetectionTile({
    super.key,
    this.probeFactory = CompatibilityProbe.new,
  });

  final CompatibilityProbeFactory probeFactory;

  @override
  SettingsTerms get terms => const SettingsTerms(
    'Detect best configuration',
    keywords:
        'test video playback compatibility renderer decoder hardware '
        'acceleration fix black green screen stutter',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playerSessionProvider) != null;
    return SettingsTile(
      icon: Icons.monitor_heart_outlined,
      title: 'Detect best configuration',
      subtitle: 'Finds what plays each video format best, using bundled test videos on this device.',
      disabledBecause: playing
          ? 'Close the player to run the compatibility test.'
          : null,
      trailing: SButton(
        label: 'Detect',
        onPressed: playing
            ? null
            : () => detectVideoCompatibility(context, ref, probeFactory),
      ),
    );
  }
}
