import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/download_place.dart';
import '../../library/group_offline.dart';
import '../pages/downloads/downloads_tabs.dart';
import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';
import 'download_button.dart';
import 'menu.dart';

/// Downloads several items together, reading like each one's own
/// [DownloadButton]: a download glyph, a spinning ring while torrents are
/// found, the group's share as a ring while it downloads, then a check. A
/// ghost button with words where there is room, an icon button on compact
/// widths. Once anything is started or downloaded it opens a menu.
class GroupDownloadButton extends ConsumerWidget {
  const GroupDownloadButton({
    super.key,
    required this.group,
    required this.complete,
    required this.noun,
    required this.name,
    required this.place,
    required this.onDownload,
    required this.onPause,
    required this.onCancel,
    required this.onDelete,
    this.iconOnly = false,
  });

  final GroupOffline group;

  /// Everything the group could download is on this device.
  final bool complete;

  /// What actions call it, e.g. `season`.
  final String noun;

  /// What tooltips call it mid-sentence, e.g. `season 3`.
  final String name;

  /// Where the group is on the Downloads page.
  final DownloadPlace place;
  final VoidCallback onDownload;
  final ValueChanged<bool> onPause;
  final VoidCallback onCancel;

  /// Without words whatever the window, for a narrow place in a wide one.
  final bool iconOnly;

  /// Deletes the group's downloads, finished ones included.
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = group;
    final subject = '${name[0].toUpperCase()}${name.substring(1)}';
    final c = context.colors;
    final percent = '${(s.progress * 100).floor()}%';
    void openDownloads() => ref.showDownloads(place);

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
            s.downloaded > 0 ? '${s.downloaded} downloaded' : 'Download $noun',
            s.downloaded > 0 ? '$subject partly downloaded' : 'Download $name',
          );
    Widget trigger(VoidCallback onTap) => iconOnly || context.screen.compact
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
    if (!s.busy && !s.active && !complete && s.downloaded == 0) {
      return trigger(onDownload);
    }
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
        if (s.downloaded > 0)
          MenuAction(
            'Delete $noun',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onPressed: onDelete,
          ),
      ],
      builder: (context, menu) =>
          trigger(() => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}
