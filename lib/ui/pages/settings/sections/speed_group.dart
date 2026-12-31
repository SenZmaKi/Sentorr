import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

const _kilobyte = 1024;

/// [about], after a limit in the megabits internet plans are sold in.
String _speed(int bytesPerSecond, String about) => bytesPerSecond == 0
    ? about
    : 'About ${(bytesPerSecond * 8 / 1e6).toStringAsFixed(1)} Mbps. $about';

/// The one torrent session's limits: streams and downloads share them, and
/// changes apply at once.
class SpeedGroup extends ConsumerWidget {
  const SpeedGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(settingsProvider.select((s) => s.network));
    void edit(NetworkSettings Function(NetworkSettings) change) => ref
        .read(settingsProvider.notifier)
        .update((a) => a.copyWith(network: change(a.network)));
    return SettingsGroup(
      title: 'Speed',
      description: 'Shared by streams and downloads; applies at once',
      children: [
        SettingsTile(
          icon: Icons.arrow_downward_rounded,
          title: 'Download limit',
          subtitle: _speed(
            n.downloadLimitBytesPerSecond,
            'Peers on your own network are not limited',
          ),
          keywords: 'speed bandwidth throttle data usage slow maximum',
          trailing: LimitField(
            value: (n.downloadLimitBytesPerSecond / _kilobyte).ceil(),
            presets: const {0: 'Unlimited'},
            example: 5000,
            min: 10,
            unit: 'KB/s',
            semanticLabel: 'Download limit',
            onChanged: (v) => edit(
              (n) => n.copyWith(downloadLimitBytesPerSecond: v * _kilobyte),
            ),
          ),
        ),
        SettingsTile(
          icon: Icons.arrow_upward_rounded,
          title: 'Upload limit',
          subtitle: _speed(
            n.uploadLimitBytesPerSecond,
            'What you share back while torrents run',
          ),
          keywords: 'speed bandwidth throttle seeding share data usage maximum',
          trailing: LimitField(
            value: (n.uploadLimitBytesPerSecond / _kilobyte).ceil(),
            presets: const {0: 'Unlimited'},
            example: 200,
            min: 10,
            unit: 'KB/s',
            semanticLabel: 'Upload limit',
            onChanged: (v) => edit(
              (n) => n.copyWith(uploadLimitBytesPerSecond: v * _kilobyte),
            ),
          ),
        ),
        SettingsTile(
          icon: Icons.lan_outlined,
          title: 'Connections',
          subtitle: 'Most peers connected at once, across all torrents',
          keywords: 'peers sockets limit maximum',
          trailing: NumberField(
            value: n.maxConnections,
            min: 10,
            max: 2000,
            unit: 'peers',
            semanticLabel: 'Most connections',
            onSubmitted: (v) => edit((n) => n.copyWith(maxConnections: v)),
          ),
        ),
      ],
    );
  }
}
