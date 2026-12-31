import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/notifier.dart';
import '../../components/buttons.dart';
import '../../components/navigation.dart';
import '../../components/remote/remote.dart';
import '../../components/selection/selection_item.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/open_folder.dart';
import '../../shared/theme/theme.dart';
import 'downloads_tabs.dart';

/// Heads the Downloads page: its tabs, with how much each holds, and what
/// can be done with the whole of one.
class DownloadsHeader extends ConsumerWidget {
  const DownloadsHeader({
    super.key,
    required this.tab,
    required this.segments,
    required this.compact,
    required this.hasFolder,
  });

  final DownloadsTab tab;

  /// The tabs there are and how many downloads are in each.
  final Map<DownloadsTab, int> segments;
  final bool compact;

  /// The tab's files are in a folder to open.
  final bool hasFolder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = context.input == InputMode.remote;
    final tabs = SegmentedTabs(
      value: tab,
      segments: {
        for (final MapEntry(:key, :value) in segments.entries)
          key: _label(switch (key) {
            DownloadsTab.ongoing => 'Ongoing',
            DownloadsTab.complete => 'Complete',
            DownloadsTab.smart => 'Smart',
          }, value),
      },
      onChanged: ref.read(downloadsTabProvider.notifier).pick,
    );
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: remote
                ? InitialFocus(child: FocusGroup(child: tabs))
                // Three tabs outgrow a phone beside the buttons.
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: tabs,
                  ),
          ),
        ),
        const SizedBox(width: Space.s8),
        SelectButton(labelled: !compact),
        // A TV has nothing to open folders with.
        if (hasFolder && !remote)
          compact
              ? SIconButton(
                  icon: Icons.folder_open_rounded,
                  tooltip: 'Open folder',
                  onPressed: () => _openFolder(ref),
                )
              : SButton.ghost(
                  label: 'Open folder',
                  icon: Icons.folder_open_rounded,
                  onPressed: () => _openFolder(ref),
                ),
      ],
    );
  }

  static String _label(String name, int count) =>
      count == 0 ? name : '$name  $count';

  static void _openFolder(WidgetRef ref) =>
      openFolder(ref.read(downloadsDirectoryProvider));
}
