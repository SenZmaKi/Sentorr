import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/group_offline.dart';
import '../pages/downloads/downloads_page.dart';
import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'app_shell.dart';
import 'buttons.dart';
import 'download_button.dart';
import 'menu.dart';

/// Downloads several items together, reading like each one's own
/// [DownloadButton]: a download glyph, a spinning ring while torrents are
/// found, the group's share as a ring while it downloads, then a check. A
/// ghost button with words where there is room, an icon button on compact
/// widths. Once started it opens a menu.
class GroupDownloadButton extends ConsumerWidget {
  const GroupDownloadButton({
    super.key,
    required this.group,
    required this.complete,
    required this.noun,
    required this.name,
    required this.onDownload,
    required this.onPause,
    required this.onCancel,
  });

  final GroupOffline group;

  /// Everything the group could download is on this device.
  final bool complete;

  /// What actions call it, e.g. `season`.
  final String noun;

  /// What tooltips call it mid-sentence, e.g. `season 3`.
  final String name;
  final VoidCallback onDownload;
  final ValueChanged<bool> onPause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = group;
    final subject = '${name[0].toUpperCase()}${name.substring(1)}';
    final c = context.colors;
    final percent = '${(s.progress * 100).floor()}%';
    void openDownloads() {
      ref.read(appDestinationProvider.notifier).go(AppDestination.downloads);
      ref
          .read(downloadsTabProvider.notifier)
          .pick(
            s.busy || s.active ? DownloadsTab.ongoing : DownloadsTab.complete,
          );
    }

    final (Widget glyph, String label, String tooltip) = s.busy
        ? (
            const DownloadRing(),
            s.finding ? 'Finding torrents' : 'Preparing',
            s.finding ? 'Finding torrents for $name' : 'Preparing $name',
          )
        : s.active
        ? (
            DownloadRing(
              value: s.progress,
              glyph: s.allPaused
                  ? Icons.pause_rounded
                  : Icons.arrow_downward_rounded,
            ),
            s.allPaused
                ? 'Paused $percent'
                : s.copying == s.transferring
                ? 'Copying $percent'
                : 'Downloading $percent',
            s.allPaused
                ? '$subject paused · $percent'
                : s.copying == s.transferring
                ? 'Copying $name · $percent'
                : 'Downloading $name · $percent',
          )
        : complete
        ? (
            Icon(
              Icons.download_done_rounded,
              size: IconSizes.control,
              color: c.success,
            ),
            'Downloaded',
            '$subject downloaded',
          )
        : (
            Icon(
              Icons.download_for_offline_outlined,
              size: IconSizes.control,
              color: c.foreground,
            ),
            s.downloaded > 0 ? 'Download the rest' : 'Download $noun',
            s.downloaded > 0 ? 'Download the rest of $name' : 'Download $name',
          );
    Widget trigger(VoidCallback onTap) => context.screen.compact
        ? SIconButton(
            icon: Icons.download_for_offline_outlined,
            glyph: glyph,
            tooltip: tooltip,
            onPressed: onTap,
          )
        : Tooltip(
            message: tooltip,
            child: SButton(
              variant: ButtonVariant.ghost,
              label: label,
              leading: glyph,
              onPressed: onTap,
            ),
          );
    if (!s.busy && !s.active && !complete) return trigger(onDownload);
    return ActionMenu(
      title: subject,
      actions: [
        if (s.active)
          s.allPaused
              ? MenuAction(
                  'Resume $noun',
                  icon: Icons.play_arrow_rounded,
                  onPressed: () => onPause(false),
                )
              : MenuAction(
                  'Pause $noun',
                  icon: Icons.pause_rounded,
                  onPressed: () => onPause(true),
                ),
        if (!s.busy && !complete)
          MenuAction(
            'Download the rest',
            icon: Icons.download_rounded,
            onPressed: onDownload,
          ),
        MenuAction(
          'Show in Downloads',
          icon: Icons.downloading_rounded,
          onPressed: openDownloads,
        ),
        if (s.busy || s.active)
          MenuAction(
            'Cancel $noun',
            icon: Icons.close_rounded,
            destructive: true,
            onPressed: onCancel,
          ),
      ],
      builder: (context, menu) =>
          trigger(() => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}
